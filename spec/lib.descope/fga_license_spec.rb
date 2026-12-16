# frozen_string_literal: true

require 'spec_helper'

describe 'FGA license header' do
  let(:project_id) { 'P2abcde12345' }
  let(:management_key) { 'mgmt-key' }
  let(:license_body) { { rateLimitTier: 'tier', fgaLicenseType: 'enterprise' }.to_json }
  let(:requests) { [] }

  def response(code, body)
    double('response', code: code, body: body, cookies: {}, headers: {})
  end

  # Answers the license handshake with license_response, every other call with an empty body.
  def stub_server(license_response)
    allow(RestClient::Request).to receive(:execute) do |options|
      requests << options
      next license_response.call if options[:url].end_with?(LICENSE_PATH)

      response(200, '{}')
    end
  end

  def build_client(**options)
    Descope::Client.new({ project_id: project_id, management_key: management_key, log_level: 'fatal' }.merge(options))
  end

  def license_header_for(client)
    requests.clear
    yield client
    requests.last[:headers]['x-descope-fga-license']
  end

  around do |example|
    saved = ENV['DESCOPE_MANAGEMENT_KEY']
    ENV.delete('DESCOPE_MANAGEMENT_KEY')
    example.run
  ensure
    ENV['DESCOPE_MANAGEMENT_KEY'] = saved
  end

  context 'when the license has an FGA license type' do
    before { stub_server(-> { response(200, license_body) }) }

    it 'fetches the license once with the management key and a short timeout' do
      build_client
      license_calls = requests.select { |r| r[:url].end_with?(LICENSE_PATH) }
      expect(license_calls.size).to eq(1)
      expect(license_calls.first[:method]).to eq(:get)
      expect(license_calls.first[:timeout]).to eq(5)
      expect(license_calls.first[:headers]['Authorization']).to eq("Bearer #{project_id}:#{management_key}")
    end

    it 'sends the header on FGA requests' do
      expect(license_header_for(build_client, &:fga_load_schema)).to eq('enterprise')
    end

    it 'sends the header on authz requests' do
      expect(license_header_for(build_client, &:authz_load_schema)).to eq('enterprise')
    end

    it 'does not send the header on other requests' do
      expect(license_header_for(build_client, &:load_all_tenants)).to be_nil
    end
  end

  context 'when the license has no FGA license type' do
    before { stub_server(-> { response(200, { rateLimitTier: 'tier' }.to_json) }) }

    it 'does not send the header' do
      expect(license_header_for(build_client, &:fga_load_schema)).to be_nil
    end
  end

  context 'when the license fetch fails' do
    it 'does not raise on an error response' do
      stub_server(-> { response(500, 'boom') })
      client = nil
      expect { client = build_client }.not_to raise_error
      expect(license_header_for(client, &:fga_load_schema)).to be_nil
    end

    it 'does not raise on a timeout' do
      stub_server(-> { raise RestClient::Exceptions::ReadTimeout })
      client = nil
      expect { client = build_client }.not_to raise_error
      expect(license_header_for(client, &:fga_load_schema)).to be_nil
    end
  end

  context 'without a management key' do
    it 'does not fetch the license' do
      stub_server(-> { response(200, license_body) })
      build_client(management_key: nil)
      expect(requests).to be_empty
    end
  end
end
