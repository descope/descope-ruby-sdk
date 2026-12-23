# frozen_string_literal: true

require 'spec_helper'

# Signs real tokens and stubs only the RestClient boundary, so the claims go through JWT verification.
describe 'token audience and subject' do
  let(:project_id) { 'P2abcde12345' }
  let(:rsa) { OpenSSL::PKey::RSA.generate(2048) }
  let(:jwk) { JWT::JWK.new(rsa, kid: 'rsa-kid', use: 'sig', alg: 'RS256').export.transform_keys(&:to_s) }
  let(:client) { Descope::Client.new(project_id: project_id, log_level: 'fatal') }
  let(:refresh_token) { token('drn' => 'DSR') }

  def token(claims = {})
    payload = { 'drn' => 'DS', 'sub' => 'user123', 'iss' => project_id, 'exp' => Time.now.to_i + 600 }.merge(claims)
    JWT.encode(payload, rsa, 'RS256', kid: 'rsa-kid')
  end

  def serve(routes = {})
    routes = { "/v3/keys/#{project_id}" => { keys: [jwk] } }.merge(routes)
    allow(client.auth_http).to receive(:call) do |_method, url, _timeout, _headers, _body|
      body = routes.fetch(URI(url).path)
      double('response', code: 200, body: body.to_json, cookies: {}, headers: {})
    end
  end

  around do |example|
    saved = ENV.delete('DESCOPE_PUBLIC_KEY')
    example.run
  ensure
    ENV['DESCOPE_PUBLIC_KEY'] = saved if saved
  end

  def raise_audience_error
    raise_error(
      an_instance_of(Descope::AuthException).and(
        having_attributes(error_data: { code: 401 }, message: /Invalid audience/)
      )
    )
  end

  context '.validate_token' do
    before { serve }

    it 'accepts a token whose aud contains the audience' do
      expect(client.validate_token(token('aud' => 'api'), 'api')['aud']).to eq('api')
      expect(client.validate_token(token('aud' => %w[web api]), 'api')['aud']).to eq(%w[web api])
      expect(client.validate_token(token('aud' => 'api'), %w[api other])['aud']).to eq('api')
      expect(client.validate_token(token('aud' => %w[web api]), %w[api other])['aud']).to eq(%w[web api])
    end

    it 'rejects a token with another aud' do
      expect { client.validate_token(token('aud' => 'web'), 'api') }.to raise_audience_error
      expect { client.validate_token(token('aud' => %w[web app]), %w[api other]) }.to raise_audience_error
    end

    it 'rejects a token without aud' do
      expect { client.validate_token(token, 'api') }.to raise_audience_error
      expect { client.validate_token(token, %w[api other]) }.to raise_audience_error
      expect { client.validate_token(token('aud' => []), 'api') }.to raise_audience_error
    end

    it 'fails closed when the given audience is empty' do
      expect { client.validate_token(token('aud' => 'api'), []) }.to raise_audience_error
      expect { client.validate_token(token, []) }.to raise_audience_error
      expect { client.validate_token(token, '') }.to raise_audience_error
      expect { client.validate_token(token, [nil]) }.to raise_audience_error
    end

    it 'does not check aud when no audience is given' do
      expect(client.validate_token(token('aud' => 'web'))['aud']).to eq('web')
      expect(client.validate_token(token)).not_to have_key('aud')
    end
  end

  context '.validate_session' do
    before { serve }

    it 'enforces the audience' do
      session = client.validate_session(session_token: token('aud' => 'api'), audience: 'api')
      expect(session['sessionToken']['aud']).to eq('api')

      expect { client.validate_session(session_token: token('aud' => 'web'), audience: 'api') }.to raise_audience_error
      expect { client.validate_session(session_token: token, audience: 'api') }.to raise_audience_error
    end
  end

  context '.refresh_session' do
    it 'accepts a refresh token without aud when the new session token matches' do
      serve('/v1/auth/refresh' => { sessionJwt: token('aud' => 'api') })

      session = client.refresh_session(refresh_token: refresh_token, audience: 'api')
      expect(session['sessionToken']['aud']).to eq('api')
      expect(session['refreshSessionToken']).not_to have_key('aud')
    end

    it 'accepts a rotated refresh token without aud' do
      rotated = token('drn' => 'DSR', 'jti' => 'rotated')
      serve('/v1/auth/refresh' => { sessionJwt: token('aud' => 'api'), refreshJwt: rotated })

      session = client.refresh_session(refresh_token: refresh_token, audience: 'api')
      expect(session['refreshSessionToken']['jwt']).to eq(rotated)
    end

    it 'rejects a new session token with a wrong or missing aud' do
      serve('/v1/auth/refresh' => { sessionJwt: token('aud' => 'web') })
      expect { client.refresh_session(refresh_token: refresh_token, audience: 'api') }.to raise_audience_error

      serve('/v1/auth/refresh' => { sessionJwt: token })
      expect { client.refresh_session(refresh_token: refresh_token, audience: 'api') }.to raise_audience_error
    end

    it 'rejects a response without a session token to check' do
      serve('/v1/auth/refresh' => { cookieDomain: 'example.com' })
      expect { client.refresh_session(refresh_token: refresh_token, audience: 'api') }
        .to raise_error(Descope::AuthException, /no session token/)
    end
  end

  context '.validate_and_refresh_session' do
    it 'refreshes a session with another aud and enforces the audience on the new one' do
      args = { session_token: token('aud' => 'web'), refresh_token: refresh_token, audience: 'api' }

      serve('/v1/auth/refresh' => { sessionJwt: token('aud' => 'api') })
      expect(client.validate_and_refresh_session(**args)['sessionToken']['aud']).to eq('api')

      serve('/v1/auth/refresh' => { sessionJwt: token('aud' => 'web') })
      expect { client.validate_and_refresh_session(**args) }.to raise_audience_error
    end
  end

  context '.exchange_access_key' do
    let(:key_claims) { { 'sub' => 'K123' } }

    def serve_exchange(claims = {})
      serve('/v1/auth/accesskey/exchange' => { keyId: 'K123', sessionJwt: token(key_claims.merge(claims)) })
    end

    it 'returns the session token and keyId without a refresh token' do
      serve_exchange

      response = client.exchange_access_key(access_key: 'abc')
      expect(response).to include('keyId' => 'K123', 'projectId' => project_id)
      expect(response['sessionToken']).to include(key_claims)
      expect(response).not_to include('refreshSessionToken', 'userId', 'cookieData')
    end

    it 'sends the access key, login options and audience' do
      serve_exchange('aud' => 'api')

      client.exchange_access_key(access_key: 'abc', login_options: { customClaims: { k1: 'v1' } }, audience: 'api')
      expect(client.auth_http).to have_received(:call).with(
        :post,
        end_with('/v1/auth/accesskey/exchange'),
        anything,
        hash_including('Authorization' => "Bearer #{project_id}:abc"),
        { loginOptions: { customClaims: { k1: 'v1' } }, audience: 'api' }.to_json
      )
    end

    it 'accepts a session token with a matching aud' do
      serve_exchange('aud' => 'api')

      response = client.exchange_access_key(access_key: 'abc', audience: 'api')
      expect(response['keyId']).to eq('K123')
      expect(response['sessionToken']['aud']).to eq('api')
    end

    it 'rejects a session token with a wrong or missing aud' do
      serve_exchange('aud' => 'web')
      expect { client.exchange_access_key(access_key: 'abc', audience: 'api') }.to raise_audience_error

      serve_exchange
      expect { client.exchange_access_key(access_key: 'abc', audience: 'api') }.to raise_audience_error
    end

    it 'rejects a response without any token' do
      serve('/v1/auth/accesskey/exchange' => { keyId: 'K123' })
      expect { client.exchange_access_key(access_key: 'abc') }
        .to raise_error(Descope::AuthException, /Could not find sessionJwt/)
    end
  end

  context 'userId and keyId' do
    it 'takes userId from sub, not iss' do
      serve('/v1/auth/refresh' => { sessionJwt: token })

      expect(client.validate_session(session_token: token)).to include('userId' => 'user123', 'projectId' => project_id)
      expect(client.refresh_session(refresh_token: refresh_token))
        .to include('userId' => 'user123', 'projectId' => project_id)
    end

    it 'prefers dsub, which holds the user ID when a JWT Template overrides sub' do
      serve
      session = client.validate_session(session_token: token('sub' => 'user@example.com', 'dsub' => 'user123'))
      expect(session['userId']).to eq('user123')
    end

    it 'falls back to the refresh token when there is no session token' do
      serve('/v1/auth/refresh' => { cookieDomain: 'example.com' })
      expect(client.refresh_session(refresh_token: refresh_token)['userId']).to eq('user123')
    end

    it 'takes keyId from sub' do
      props = client.send(:adjust_properties, { 'sessionToken' => { 'iss' => project_id, 'sub' => 'K123' } }, false)
      expect(props).to include('keyId' => 'K123', 'projectId' => project_id)
    end
  end
end
