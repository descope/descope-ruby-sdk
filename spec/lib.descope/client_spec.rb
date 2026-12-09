require 'spec_helper'

describe Descope::Client do
  shared_examples_for 'v1 API client' do
    it { should be_a Descope::Api::V1 }
    it { should be_a Descope::Api::V1::Management }
    it { should be_a Descope::Api::V1::Management::User }
    it { should be_a Descope::Api::V1::Management::Flow }
    it { should be_a Descope::Api::V1::Management::AccessKey }
    it { should be_a Descope::Api::V1::Management::Tenant }
    it { should be_a Descope::Api::V1::Management::Permission }
    it { should be_a Descope::Api::V1::Management::Role }
    it { should be_a Descope::Api::V1::Management::Project }
    it { should be_a Descope::Api::V1::Management::Authz }
    it { should be_a Descope::Api::V1::Management::Audit }
    it { should be_a Descope::Api::V1::Session }
    it { should be_a Descope::Api::V1::Auth }
    it { should be_a Descope::Api::V1::Auth::Password }
    it { should be_a Descope::Api::V1::Auth::EnchantedLink }
    it { should be_a Descope::Api::V1::Auth::MagicLink }
    it { should be_a Descope::Api::V1::Auth::OAuth }
    it { should be_a Descope::Api::V1::Auth::OTP }
    it { should be_a Descope::Api::V1::Auth::SAML }
    it { should be_a Descope::Api::V1::Auth::SAML }
    it { should be_a Descope::Api::V1::Auth::TOTP }
  end

  let(:project_id) { 'P2AbcZVJYEUBGhX8LNjItawh5nAp' }
  let(:management_key) { 'Abcdefg' }

  describe 'V1 client with token' do
    # The management key triggers the license handshake at construction.
    before do
      allow(RestClient::Request).to receive(:execute).with(hash_including(url: /#{LICENSE_PATH}\z/))
                                                     .and_return(double('response', code: 200, body: '{}',
                                                                                    cookies: {}, headers: {}))
    end

    let(:subject) do
      Descope::Client.new(
        project_id:,
        management_key:
      )
    end
    it_should_behave_like 'v1 API client'
  end
end
