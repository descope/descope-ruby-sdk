# frozen_string_literal: true
require 'descope/mixins/common'
require 'addressable/uri'
require 'retryable'
require 'openssl'
require_relative '../exception'

module Descope
  module Mixins
    # HTTP-related methods
    module HTTP
      include Descope::Mixins::Common
      attr_accessor :headers, :base_uri, :timeout, :retry_count

      DEFAULT_RETRIES = 3
      MAX_ALLOWED_RETRIES = 10
      MAX_REQUEST_RETRY_JITTER = 250
      MAX_REQUEST_RETRY_DELAY = 1000
      MIN_REQUEST_RETRY_DELAY = 250
      BASE_DELAY = 100

      HTTP_METHODS = %i[get post put patch delete].freeze
      FGA_LICENSE_PATHS = %w[/mgmt/fga/ /mgmt/authz/].freeze

      HTTP_METHODS.each do |method|
        define_method(method) do |uri, body = {}, extra_headers = {}, pswd = nil|
          body = body.delete_if { |_, v| v.nil? }

          # The Authorization header travels with the request rather than being merged into the
          # shared @headers, so concurrent requests cannot send each other's credentials.
          headers = authorization_header(pswd).merge(protocol_version_header, fga_license_header(uri),
                                                     extra_headers || {})

          @logger.debug "request => method: #{method}, uri: #{uri}, body: #{body}, extra_headers: #{extra_headers}}"
          request_with_retry(method, uri, body, headers)
        end
      end

      def retry_options
        sleep_timer = lambda do |attempt|
          wait = BASE_DELAY * (2**attempt - 1) # Exponential delay with each subsequent request attempt.
          wait += rand(wait + 1..wait + MAX_REQUEST_RETRY_JITTER) # Add jitter to the delay window.
          wait = [MAX_REQUEST_RETRY_DELAY, wait].min # Cap delay at MAX_REQUEST_RETRY_DELAY.
          wait = [MIN_REQUEST_RETRY_DELAY, wait].max # Ensure delay is no less than MIN_REQUEST_RETRY_DELAY.
          wait / 1000.to_f.round(2) # convert ms to seconds
        end

        tries = 1 + [Integer(retry_count || DEFAULT_RETRIES), MAX_ALLOWED_RETRIES].min # Cap retries at MAX_ALLOWED_RETRIES

        {
          tries: tries,
          sleep: sleep_timer,
          on: Descope::RateLimitException
        }
      end

      def safe_parse_json(body, cookies: {}, headers: {})
        @logger.debug "response => #{JSON.parse(body.to_s)}"
        res = JSON.parse(body.to_s)

        # Handle DS and DSR cookies in response.
        # First check RestClient's cookies (works for same-domain cookies)
        extracted_cookies = {}
        if cookies.key?(SESSION_COOKIE_NAME)
          extracted_cookies[SESSION_COOKIE_NAME] = cookies[SESSION_COOKIE_NAME]
        end
        if cookies.key?(REFRESH_SESSION_COOKIE_NAME)
          extracted_cookies[REFRESH_SESSION_COOKIE_NAME] = cookies[REFRESH_SESSION_COOKIE_NAME]
        end

        # If no cookies found via RestClient, parse Set-Cookie headers directly
        # This handles custom domain cookies that RestClient filters out
        if extracted_cookies.empty? && headers.respond_to?(:[])
          set_cookie_headers = headers[:set_cookie] || headers['set-cookie'] || headers['Set-Cookie'] || []
          set_cookie_headers = [set_cookie_headers] unless set_cookie_headers.is_a?(Array)

          set_cookie_headers.each do |cookie_header|
            next unless cookie_header.is_a?(String)
            
            # Parse DS cookie (session token)
            if cookie_header.include?("#{SESSION_COOKIE_NAME}=")
              cookie_value = parse_cookie_value(cookie_header, SESSION_COOKIE_NAME)
              extracted_cookies[SESSION_COOKIE_NAME] = cookie_value if cookie_value
            end
            
            # Parse DSR cookie (refresh token)
            if cookie_header.include?("#{REFRESH_SESSION_COOKIE_NAME}=")
              cookie_value = parse_cookie_value(cookie_header, REFRESH_SESSION_COOKIE_NAME)
              extracted_cookies[REFRESH_SESSION_COOKIE_NAME] = cookie_value if cookie_value
            end
          end
        end

        # Add extracted cookies to response if any were found
        unless extracted_cookies.empty?
          res['cookies'] = extracted_cookies
        end

        res
      rescue JSON::ParserError
        body
      end

      def parse_cookie_value(cookie_header, cookie_name)
        # Extract cookie value from Set-Cookie header using standard library
        # Format: "cookieName=cookieValue; attribute1=value1; attribute2=value2"
        # Extract cookie value from Set-Cookie header by splitting on semicolons
        begin
          # Extract just the cookie name=value part (before first semicolon)
          cookie_parts = cookie_header.split(';', 2)
          name_value = cookie_parts[0].strip

          # Parse the name=value pair
          if name_value.start_with?("#{cookie_name}=")
            # Extract value after the '=' sign
            cookie_value = name_value.split('=', 2)[1]
            # Return cookie value (JWT tokens should not be URL-decoded)
            cookie_value.strip.then { |v| v.empty? ? nil : v }
          else
            nil
          end
        rescue StandardError => e
          @logger.warn("Failed to parse cookie '#{cookie_name}' from Set-Cookie header: #{e.message}")
          nil
        end
      end

      def encode_uri(uri)
        encoded_uri = base_uri ? Addressable::URI.parse(uri).normalize : Addressable::URI.escape(uri)
        @logger.debug "will call #{url(encoded_uri)}"
        url(encoded_uri)
      end

      def url(path)
        "#{@base_uri}#{path}"
      end

      def add_headers(h = {})
        raise ArgumentError, 'Headers must be an object which responds to #to_hash' unless h.respond_to?(:to_hash)

        @headers ||= {}
        @headers.merge!(h.to_hash)
      end

      # Protocol version 2 lets the server issue ML-DSA session tokens, so it is sent only while
      # @send_protocol_version says the SDK holds an ML-DSA key to verify them with.
      def protocol_version_header
        @send_protocol_version&.call ? { 'x-descope-protocol-version' => '2' } : {}
      end

      def fga_license_header(uri)
        license = @fga_license_type&.call
        return {} if license.to_s.empty? || FGA_LICENSE_PATHS.none? { |path| uri.to_s.include?(path) }

        { 'x-descope-fga-license' => license }
      end

      # Everything after the project ID in the bearer is either a token or a management key, so
      # none of it belongs in a log line.
      def mask_authorization(headers)
        authorization = headers['Authorization']
        return headers if authorization.nil?

        headers.merge('Authorization' => authorization.sub(/\A(Bearer [^:]*):.*\z/, '\1:***'))
      end

      def request_with_retry(method, uri, body = {}, extra_headers = {}, pswd = nil)
        Retryable.retryable(retry_options) do
          request(method, uri, body, extra_headers)
        end
      end

      def request(method, uri, body = {}, extra_headers = {})
        request_headers = @headers.merge(extra_headers)

        @logger.debug "base url: #{@base_uri}"
        @logger.debug "request method: #{method}, uri: #{uri}, body: #{body}, " \
                      "headers: #{mask_authorization(request_headers)}"
        result = case method
                 when :get, :delete
                   call(method, encode_uri(uri), timeout, request_headers.merge({ params: body }))
                 else
                   call(method, encode_uri(uri), timeout, request_headers, body.to_json)
                 end

        raise Descope::Unsupported.new('No response from server', code: 400) unless result.respond_to?(:code)

        @logger.info("API Request: [#{method}] #{uri} - Response Code: #{result.code}")

        case result.code
        when 200...226 then safe_parse_json(result.body, cookies: result.cookies, headers: result.headers)
        when 400       then raise Descope::BadRequest.new(result.body, code: result.code, headers: result.headers)
        when 401       then raise Descope::Unauthorized.new(result.body, code: result.code, headers: result.headers)
        when 403       then raise Descope::AccessDenied.new(result.body, code: result.code, headers: result.headers)
        when 404       then raise Descope::NotFound.new(result.body, code: result.code, headers: result.headers)
        when 405       then raise Descope::MethodNotAllowed.new(result.body, code: result.code, headers: result.headers)
        when 429       then raise Descope::RateLimitException.new(result.body, code: result.code, headers: result.headers)
        when 500       then raise Descope::ServerError.new(result.body, code: result.code, headers: result.headers)
        else
          raise Descope::Unsupported.new(result.body, code: result.code, headers: result.headers)
        end
      end

      def call(method, url, timeout, headers, body = nil)
        request_options = {
          method: method,
          url: url,
          timeout: timeout,
          headers: headers,
          payload: body
        }

        # Disable TLS verification only when explicitly configured (local development)
        if @skip_verify
          request_options[:verify_ssl] = OpenSSL::SSL::VERIFY_NONE
        end

        RestClient::Request.execute(request_options)
      rescue RestClient::Exception => e
        case e
        when RestClient::RequestTimeout
          raise Descope::RequestTimeout.new(e.message)
        else
          return e.response
        end
      end
    end
  end
end

