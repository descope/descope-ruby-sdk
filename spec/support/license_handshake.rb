# frozen_string_literal: true

# Clients built with a management key fetch the license at construction.
RSpec.shared_context 'stubbed license handshake' do
  before do
    allow(RestClient::Request).to receive(:execute).with(hash_including(url: /#{LICENSE_PATH}\z/))
                                                   .and_return(double('response', code: 200, body: '{}',
                                                                                  cookies: {}, headers: {}))
  end
end
