# frozen_string_literal: true

require 'spec_helper'

# Drives a Descope::Client with the RestClient boundary stubbed, so the key fetch, the v2 fallback,
# token verification and the protocol version header all run through the real request path.
describe 'ML-DSA-44 session tokens' do
  let(:project_id) { 'P2abcde12345' }
  let(:v3_path) { "/v3/keys/#{project_id}" }
  let(:v2_path) { "/v2/keys/#{project_id}" }
  let(:ml_dsa) { OpenSSL::PKey.generate_key('ML-DSA-44') }
  let(:rsa) { OpenSSL::PKey::RSA.generate(2048) }
  let(:ml_dsa_jwk) do
    { 'kty' => 'AKP', 'alg' => 'ML-DSA-44', 'kid' => 'mldsa-kid', 'use' => 'sig',
      'pub' => JWT::Base64.url_encode(ml_dsa.raw_public_key) }
  end
  let(:rsa_jwk) { JWT::JWK.new(rsa, kid: 'rsa-kid', use: 'sig', alg: 'RS256').export.transform_keys(&:to_s) }
  let(:both_keys) { [200, { keys: [rsa_jwk, ml_dsa_jwk] }.to_json] }
  let(:rsa_keys) { [200, { keys: [rsa_jwk] }.to_json] }
  let(:claims) { { 'sub' => 'user123', 'iss' => project_id, 'exp' => Time.now.to_i + 600 } }
  let(:rsa_token) { JWT.encode(claims, rsa, 'RS256', kid: 'rsa-kid') }

  def ml_dsa_token(header = { 'alg' => 'ML-DSA-44', 'kid' => 'mldsa-kid', 'typ' => 'JWT' }, payload = claims)
    signing_input = [header, payload].map { |part| JWT::Base64.url_encode(JSON.generate(part)) }.join('.')
    "#{signing_input}.#{JWT::Base64.url_encode(ml_dsa.sign(nil, signing_input))}"
  end

  def build_client(**options)
    Descope::Client.new({ project_id: project_id, log_level: 'fatal' }.merge(options))
  end

  # Serves path => [code, body] on both HTTP clients and records each request's path and headers.
  def serve(client, routes)
    requests = []
    [client.auth_http, client.mgmt_http].each do |http|
      allow(http).to receive(:call) do |_method, url, _timeout, headers, _body|
        path = URI(url).path
        requests << [path, headers]
        code, body = routes.fetch(path, [200, '{}'])
        double('response', code: code, body: body, cookies: {}, headers: {})
      end
    end
    requests
  end

  before(:all) do
    OpenSSL::PKey.generate_key('ML-DSA-44')
  rescue OpenSSL::PKey::PKeyError
    raise if ENV['CI'] # CI runs on OpenSSL >= 3.5, so a missing ML-DSA must fail there

    skip 'ML-DSA-44 requires OpenSSL 3.5 or later'
  end

  around do |example|
    saved = ENV.delete('DESCOPE_PUBLIC_KEY')
    example.run
  ensure
    ENV['DESCOPE_PUBLIC_KEY'] = saved if saved
  end

  context 'verification' do
    let(:client) { build_client }

    before { serve(client, v3_path => both_keys) }

    it 'verifies an ML-DSA-44 token' do
      expect(client.validate_token(ml_dsa_token)['sub']).to eq('user123')
    end

    it 'still verifies an RS256 token' do
      expect(client.validate_token(rsa_token)['sub']).to eq('user123')
    end

    it 'rejects an ML-DSA-44 token with a tampered payload' do
      header, _, signature = ml_dsa_token.split('.')
      forged = "#{header}.#{JWT::Base64.url_encode(JSON.generate(claims.merge('sub' => 'admin')))}.#{signature}"
      expect { client.validate_token(forged) }.to raise_error(JWT::VerificationError)
    end

    it 'rejects a token whose alg does not match its key' do
      rs256_with_ml_dsa_kid = JWT.encode(claims, rsa, 'RS256', kid: 'mldsa-kid')
      ml_dsa_with_rsa_kid = ml_dsa_token({ 'alg' => 'ML-DSA-44', 'kid' => 'rsa-kid' })
      [rs256_with_ml_dsa_kid, ml_dsa_with_rsa_kid].each do |token|
        expect { client.validate_token(token) }.to raise_error(Descope::AuthException, /does not match/)
      end
    end

    it 'rejects an unsigned token' do
      token = JWT.encode(claims, nil, 'none', kid: 'rsa-kid')
      expect { client.validate_token(token) }.to raise_error(Descope::AuthException, /missing property: alg/)
    end

    it 'rejects an HS256 token keyed with the RSA public key' do
      token = JWT.encode(claims, rsa.public_key.to_pem, 'HS256', kid: 'rsa-kid')
      expect { client.validate_token(token) }.to raise_error(Descope::AuthException, /does not match/)
    end
  end

  context 'key fetch' do
    let(:client) { build_client }

    it 'falls back to v2 when v3 is not found' do
      requests = serve(client, v3_path => [404, '{"errorCode":"E000000"}'], v2_path => rsa_keys)
      expect(client.validate_token(rsa_token)['sub']).to eq('user123')
      expect(requests.map(&:first)).to eq([v3_path, v2_path])
    end

    it 'falls back to v2 when v3 answers with something other than a key set' do
      requests = serve(client, v3_path => [200, '<html><body>Not here</body></html>'], v2_path => rsa_keys)
      expect(client.validate_token(rsa_token)['sub']).to eq('user123')
      expect(requests.map(&:first)).to eq([v3_path, v2_path])
    end

    it 'does not fall back to v2 when v3 fails or has no keys' do
      [[503, 'unavailable'], [200, '{"keys":[]}']].each do |v3_response|
        client = build_client
        requests = serve(client, v3_path => v3_response, v2_path => rsa_keys)
        expect { client.validate_token(rsa_token) }.to raise_error(Descope::Exception)
        expect(requests.map(&:first)).to eq([v3_path])
      end
    end

    it 'skips an ML-DSA key that OpenSSL cannot load and keeps the classical keys' do
      allow(OpenSSL::PKey).to receive(:read).and_call_original
      allow(OpenSSL::PKey).to receive(:read).with(start_with(ml_dsa.public_to_der[0, 22]))
                                            .and_raise(OpenSSL::PKey::PKeyError, 'unsupported')
      requests = serve(client, v3_path => both_keys)
      expect(client.validate_token(rsa_token)['sub']).to eq('user123')
      expect { client.validate_token(ml_dsa_token) }.to raise_error(Descope::AuthException, /Public key not found/)
      client.me('refresh-token')
      expect(requests.last[1]).not_to have_key('x-descope-protocol-version')
    end
  end

  context 'protocol version header' do
    def protocol_versions_after_fetch(client, keys)
      requests = serve(client, v3_path => keys)
      client.validate_token(rsa_token)
      client.me('refresh-token')
      client.mgmt_get('/v1/mgmt/some/path')
      requests.map { |_, headers| headers['x-descope-protocol-version'] }
    end

    it 'is sent on auth and management requests once an ML-DSA key is cached' do
      expect(protocol_versions_after_fetch(build_client, both_keys)).to eq([nil, '2', '2'])
    end

    it 'is not sent when only classical keys are cached' do
      expect(protocol_versions_after_fetch(build_client, rsa_keys)).to eq([nil, nil, nil])
    end

    it 'is never sent with a configured public key' do
      client = build_client(public_key: rsa_jwk.to_json)
      requests = serve(client, v3_path => both_keys)
      expect(client.validate_token(ml_dsa_token)['sub']).to eq('user123')
      client.me('refresh-token')
      expect(requests.map { |_, headers| headers['x-descope-protocol-version'] }).to eq([nil, nil])
    end
  end

  context 'loading AKP keys' do
    let(:client) { build_client }

    it 'rejects AKP keys for other algorithms or with a private part' do
      [ml_dsa_jwk.merge('alg' => 'ML-DSA-65'), ml_dsa_jwk.merge('priv' => 'AAAA')].each do |jwk|
        expect { client.send(:validate_and_load_public_key, jwk) }
          .to raise_error(Descope::AuthException, /Unsupported AKP key/)
      end
    end

    it 'rejects an ML-DSA-44 public key of the wrong length' do
      jwk = ml_dsa_jwk.merge('pub' => JWT::Base64.url_encode(ml_dsa.raw_public_key + 'x'))
      expect { client.send(:validate_and_load_public_key, jwk) }
        .to raise_error(Descope::AuthException, /Invalid ML-DSA-44 public key length/)
    end

    it 'rejects symmetric keys' do
      jwk = { 'kty' => 'oct', 'alg' => 'HS256', 'kid' => 'hmac-kid', 'k' => 'c2VjcmV0' }
      expect { client.send(:validate_and_load_public_key, jwk) }
        .to raise_error(Descope::AuthException, /Unsupported key type: oct/)
    end
  end
end
