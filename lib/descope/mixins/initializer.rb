# frozen_string_literal: true

require 'json'
require 'descope/http_client'

module Descope
  module Mixins
    # Helper class for initializing the Descope API
    module Initializer
      LICENSE_TIMEOUT_SECONDS = 5

      attr_accessor :public_keys, :mlock
      attr_reader :base_uri, :headers

      def initialize(config)
        options = Hash[config.map { |(k, v)| [k.to_sym, v] }]
        @base_uri = base_url(options)
        @headers = client_headers
        @project_id = options[:project_id] || ENV['DESCOPE_PROJECT_ID'] || ''
        @headers['x-descope-project-id'] = @project_id
        @public_key = options[:public_key] || ENV['DESCOPE_PUBLIC_KEY']
        @mlock = Mutex.new
        @logger = options[:logger] || begin
          log_level = options[:log_level] || ENV['DESCOPE_LOG_LEVEL'] || 'info'
          Descope::Mixins::Logging.logger_for(self.class.name, log_level, @project_id)
        end

        @logger.debug("Initializing Descope API with project_id: #{@project_id} and base_uri: #{@base_uri}")

        if @public_key.nil?
          @public_keys = {}
        else
          kid, pub_key, alg = validate_and_load_public_key(@public_key)
          @public_keys = { kid => [pub_key, alg] }
        end

        @skip_verify = options[:skip_verify]
        @secure = !@skip_verify

        # Warn if TLS verification is disabled (for development only)
        if @skip_verify
          @logger.warn('SECURITY WARNING: TLS certificate verification disabled (skip_verify=true). This is INSECURE and should only be used in local development environments.')
        end

        @management_key = options[:management_key] || ENV['DESCOPE_MANAGEMENT_KEY']
        # Sent with every authentication request so that methods whose public access has been
        # disabled can still be used. Never sent on management requests, and can - and probably
        # should - be a different management key than @management_key.
        @auth_management_key = options[:auth_management_key] || ENV['DESCOPE_AUTH_MANAGEMENT_KEY']
        @timeout_seconds = options[:timeout_seconds] || Common::DEFAULT_TIMEOUT_SECONDS
        @jwt_validation_leeway = options[:jwt_validation_leeway] || Common::DEFAULT_JWT_VALIDATION_LEEWAY

        if @project_id.to_s.empty?
          raise AuthException.new(
            'Unable to init Auth object because project_id cannot be empty. '\
                    'Set environment variable DESCOPE_PROJECT_ID or pass your Project ID to the init function.',
            code: 400
          )
        else
          initialize_api(options)
        end
      end

      def self.included(klass)
        klass.send :prepend, Initializer
      end

      def base_url(options)
        url = options[:descope_base_uri] || ENV['DESCOPE_BASE_URI'] || Common::DEFAULT_BASE_URL
        return url if url.start_with? 'http'

        raise AuthException.new('base url must start with http or https', code: 400)

      end

      def initialize_api(options)
        initialize_v1(options)
        @auth_http = http_client(@auth_management_key)
        @mgmt_http = http_client(@management_key)
        load_fga_license_type
      end

      def http_client(key, timeout: @timeout_seconds)
        HttpClient.new(
          base_uri: @base_uri,
          project_id: @project_id,
          key: key,
          headers: @headers,
          logger: @logger,
          timeout: timeout,
          skip_verify: @skip_verify,
          # never with a configured public key, which may not verify ML-DSA tokens
          send_protocol_version: -> { @public_key.nil? && @ml_dsa_key_cached },
          fga_license_type: -> { @fga_license_type }
        )
      end

      # Best effort: the client works without a license.
      def load_fga_license_type
        return if @management_key.to_s.empty?

        license = http_client(@management_key, timeout: LICENSE_TIMEOUT_SECONDS)
                  .get(Descope::Api::V1::Management::Common::LICENSE_PATH)
        @fga_license_type = license['fgaLicenseType'] if license.is_a?(Hash)
      rescue StandardError => e
        @logger.info("Failed to fetch license, continuing without it: #{e.message}")
      end

      def initialize_v1(_options)
        extend Descope::Api::V1
        extend Descope::Api::V1::Management
        extend Descope::Api::V1::Auth
        extend Descope::Api::V1::Session
      end
    end
  end
end
