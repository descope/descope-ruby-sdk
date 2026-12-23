# frozen_string_literal: true

require 'descope/mixins/common'
require 'descope/api/v1/auth/password'
require 'descope/api/v1/auth/enchantedlink'
require 'descope/api/v1/auth/magiclink'
require 'descope/api/v1/auth/oauth'
require 'descope/api/v1/auth/otp'
require 'descope/api/v1/auth/saml'
require 'descope/api/v1/auth/totp'

module Descope
  module Api
    module V1
      # Holds all the management API calls
      module Auth
        include Descope::Mixins::Common
        include Descope::Mixins::Common::EndpointsV1
        include Descope::Mixins::Common::EndpointsV2
        include Descope::Api::V1::Auth::Password
        include Descope::Api::V1::Auth::EnchantedLink
        include Descope::Api::V1::Auth::MagicLink
        include Descope::Api::V1::Auth::OAuth
        include Descope::Api::V1::Auth::OTP
        include Descope::Api::V1::Auth::SAML
        include Descope::Api::V1::Auth::TOTP


        ALGORITHM_KEY = 'alg'
        ML_DSA_44 = 'ML-DSA-44'
        ML_DSA_44_PUBLIC_KEY_BYTES = 1312
        # DER SubjectPublicKeyInfo header of an ML-DSA-44 public key (OID 2.16.840.1.101.3.4.3.17)
        ML_DSA_44_SPKI_PREFIX = ['30820532300b06096086480165030403110382052100'].pack('H*').freeze
        PUBLIC_KEYS_TTL = 600 # seconds since the last successful fetch
        PUBLIC_KEYS_REFETCH_COOLDOWN = 30 # seconds between fetches triggered by an unknown kid
        PUBLIC_KEYS_MAX_STALE = 3600 # seconds since the last successful fetch after which cached keys are not used
        private_constant :PUBLIC_KEYS_TTL, :PUBLIC_KEYS_REFETCH_COOLDOWN, :PUBLIC_KEYS_MAX_STALE,
                         :ML_DSA_44_PUBLIC_KEY_BYTES, :ML_DSA_44_SPKI_PREFIX

        # Verifies ML-DSA-44 JWS signatures (FIPS 204, RFC 9964) with OpenSSL, which implements ML-DSA from
        # version 3.5. Without it ML-DSA keys fail to load and are skipped, so only classical tokens verify.
        class MlDsa44Algorithm
          include JWT::JWA::SigningAlgorithm if defined?(JWT::JWA::SigningAlgorithm) # ruby-jwt >= 2.10

          def alg
            ML_DSA_44
          end

          def valid_alg?(alg_to_check)
            alg_to_check == ML_DSA_44
          end

          def verify(data:, signature:, verification_key:)
            verification_key.verify(nil, signature, data)
          rescue OpenSSL::PKey::PKeyError
            false
          end
        end
        private_constant :MlDsa44Algorithm

        def generate_jwt_response(response_body: nil, refresh_cookie: nil, audience: nil)
          if response_body.nil? || response_body.empty?
            raise AuthException.new('Unable to generate jwt response. Response body is empty', code: 500)
          end

          jwt_response = generate_auth_info(response_body, refresh_cookie, true, audience)
          jwt_response['user'] = response_body.key?('user') ? response_body['user'] : {}
          jwt_response['firstSeen'] = response_body.key?('firstSeen') ? response_body['firstSeen'] : true

          jwt_response
        end

        def exchange_access_key(access_key: nil, login_options: {}, audience: nil)
          # Return a new session token for the given access key
          #   Args:
          #     access_key (str): The access key
          #     audience (str|Iterable[str]|nil): Optional recipients that the JWT is intended for
          #              (must be equal to the 'aud' claim on the provided token)
          #     login_options (hash): Optional advanced controls over login parameters
          #     Return value (Hash): returns the session token from the server together with the expiry and key id
          #                          (sessionToken:Hash, keyId:str, expiration:int)
          unless (access_key.is_a?(String) || access_key.nil?) && !access_key.to_s.empty?
            raise AuthException.new('Access key should be a string!', code: 400)
          end

          res = post(EXCHANGE_AUTH_ACCESS_KEY_PATH, { loginOptions: login_options, audience: audience }, {}, access_key)
          generate_auth_info(res, nil, false, audience)
        end

        def select_tenant(tenant_id: nil, refresh_token: nil)
          validate_refresh_token_not_nil(refresh_token)
          res = post(SELECT_TENANT_PATH, { tenantId: tenant_id }, {}, refresh_token)
          @logger.debug "select_tenant response: #{res}"
          cookies = res.fetch('cookies')
          generate_jwt_response(response_body: res, refresh_cookie: cookies.fetch(REFRESH_SESSION_COOKIE_NAME, nil))
          generate_jwt_response(
            response_body: res,
            refresh_cookie: res['refreshJwt']
          )
        end

        def validate_permissions(jwt_response: nil, permissions: nil)
          # Validate that a jwt_response has been granted the specified permissions.
          # For a multi-tenant environment use validate_tenant_permissions function
          validate_tenant_permissions(jwt_response: jwt_response, permissions: permissions)
        end

        # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/AbcSize, Metrics/MethodLength
        def validate_tenant_permissions(jwt_response: nil, tenant: nil, permissions: nil)
          # Validate that a jwt_response has been granted the specified permissions on the specified tenant.
          # For a multi-tenant environment use validate_tenant_permissions function
          if permissions.is_a?(String)
            permissions = [permissions]
          else
            permissions ||= []
          end

          unless jwt_response.is_a?(Hash)
            raise Descope::ArgumentException.new(
              'Invalid JWT response hash', code: 400
            )
          end

          return false unless jwt_response

          granted_permissions = if tenant.nil? || tenant.to_s.empty?
                                  jwt_response.fetch('permissions', [])
                                else
                                  # ensure that the tenant is associated with the jwt_response
                                  @logger.debug "tenant associated jwt: #{jwt_response['tenants']&.key?(tenant)}"
                                  return false unless jwt_response['tenants'].key?(tenant)

                                  # dig is a method in Ruby for safely navigating nested data structures like hashes
                                  # and arrays. It allows you to access deeply nested values without worrying about
                                  # raising an error if a middle value is nil.
                                  tenant_permission = jwt_response.dig('tenants', tenant, 'permissions') || []
                                  tenant_permission = [] if tenant_permission.nil?
                                  if tenant_permission.is_a?(String)
                                    @logger.debug "tenant_permission string: #{tenant_permission}"
                                    [tenant_permission]
                                  else
                                    @logger.debug "tenant_permission array: #{tenant_permission}"
                                    tenant_permission
                                  end
                                end

          # Validate all permissions are granted
          permissions.all? do |permission|
            granted_permissions.include?(permission)
          end
        end

        def validate_roles(jwt_response: nil, roles: nil)
          # Validate that a jwt_response has been granted the specified roles.
          # For a multi-tenant environment use validate_tenant_roles function
          validate_tenant_roles(jwt_response: jwt_response, tenant: '', roles: roles)
        end

        def validate_tenant_roles(jwt_response: nil, tenant: nil, roles: nil)
          # Validate that a jwt_response has been granted the specified roles on the specified tenant.
          # For a multi-tenant environment use validate_tenant_roles function
          @logger.debug "Validate_tenant_roles: #{jwt_response}, #{tenant}, #{roles}"
          if roles.is_a?(String)
            roles = [roles]
          else
            roles ||= []
          end

          unless jwt_response.is_a?(Hash)
            raise Descope::ArgumentException.new(
              'Invalid JWT response hash', code: 400
            )
          end

          return false unless jwt_response

          granted_roles = if tenant.nil? || tenant.to_s.empty?
                            jwt_response.fetch('roles', [])
                          else
                            # ensure that the tenant is associated with the jwt_response
                            return false unless jwt_response['tenants'].key?(tenant)

                            # dig is a method in Ruby for safely navigating nested data structures like hashes
                            # and arrays. It allows you to access deeply nested values without worrying about
                            # raising an error if a middle value is nil.
                            tenant_roles = jwt_response.dig('tenants', tenant, 'roles') || []
                            tenant_roles = [] if tenant_roles.nil?
                            if tenant_roles.is_a?(String)
                              [tenant_roles]
                            else
                              tenant_roles
                            end
                          end

          @logger.debug "granted_roles: #{granted_roles}"
          # Validate all roles are granted
          roles.all? do |role|
            @logger.debug "granted_roles.include?(#{role}): #{granted_roles.include?(role)}"
            granted_roles.include?(role)
          end
        end

        # When an audience (a string or an array of strings) is given, the token's aud claim must contain it,
        # or at least one of its values. A token without aud is then rejected.
        def validate_token(token, audience = nil)
          @logger.debug "validating token: #{token}"
          raise AuthException.new('Token validation received empty token', code: 500) if token.nil? || token.to_s.empty?

          unverified_header = jwt_get_unverified_header(token)
          @logger.debug "unverified_header: #{unverified_header}"
          alg_header = unverified_header[ALGORITHM_KEY]
          @logger.debug "alg_header: #{alg_header}"

          if alg_header.nil? || alg_header == 'none'
            raise AuthException.new('Token header is missing property: alg', code: 500)
          end

          kid = unverified_header['kid']
          @logger.debug "kid: #{kid}"
          raise AuthException.new('Token header is missing property: kid', code: 500) if kid.nil?

          found_key = nil
          seen_fetches = @public_keys_fetches
          @mlock.synchronize do
            refresh_public_keys(kid, seen_fetches)

            found_key = @public_keys[kid]
            @logger.debug "found_key: #{found_key}"
            raise AuthException.new('Unable to validate public key. Public key not found.', code: 500) if found_key.nil?
          end

          # save reference to the found key
          # (as another thread can change the self.public_keys hash)
          @logger.debug 'checking if alg_header matches alg_from_key'
          alg_from_key = found_key[1]
          if alg_header != alg_from_key
            raise AuthException.new(
              'Algorithm signature in JWT header does not match the algorithm signature in the Public key.',
              code: 500
            )
          end

          # ML-DSA keys are stored as OpenSSL keys, classical ones as JWT::JWK
          key, algorithm = if alg_from_key == ML_DSA_44
                             [found_key[0], MlDsa44Algorithm.new]
                           else
                             [found_key[0].public_key, alg_header]
                           end
          options = { algorithm: algorithm, exp_leeway: @jwt_validation_leeway }
          options.merge!(aud: Array(audience), verify_aud: true) unless audience.nil?
          begin
            @logger.debug 'decoding token'
            claims = JWT.decode(token, key, true, options)[0] # the payload is the first index in the decoded array
          rescue JWT::ExpiredSignature => e
            raise AuthException.new(
              "Received Invalid token times error due to time glitch (between machines) during jwt validation, try to set the jwt_validation_leeway parameter (in DescopeClient) to higher value than 5sec which is the default: #{e.message}", code: 500
            )
          rescue JWT::InvalidAudError => e
            raise AuthException.new("Token audience validation failed. #{e.message}", code: 401)
          end
          claims['jwt'] = token
          @logger.debug "claims: #{claims}"
          claims
        end

        private

        def generate_auth_info(response_body, refresh_token, user_jwt, audience = nil)
          @logger.debug "generating auth info: response_body: #{response_body}, refresh_token: #{refresh_token}, user_jwt: #{user_jwt}, audience: #{audience}"
          jwt_response = {}

          # validate the session token if sessionJwt is not empty
          st_jwt = response_body.fetch('sessionJwt', '')
          unless st_jwt.empty?
            @logger.debug 'found sessionJwt in response body, adding to jwt_response'
            jwt_response[SESSION_TOKEN_NAME] = validate_token(st_jwt, audience)
          end

          # Check for session token in cookies if not found in response body
          cookies = response_body.fetch('cookies', {})
          if jwt_response[SESSION_TOKEN_NAME].nil?
            cookies.each do |cookie_name, cookie_value|
              if cookie_name == SESSION_COOKIE_NAME
                @logger.debug "found session token in cookies with name #{cookie_name}, adding to jwt_response"
                jwt_response[SESSION_TOKEN_NAME] = validate_token(cookie_value, audience)
                break
              end
            end
          end

          if !audience.nil? && jwt_response[SESSION_TOKEN_NAME].nil?
            raise AuthException.new('Unable to validate audience, no session token in response', code: 500)
          end

          # validate refresh token if refresh_token was passed or if refreshJwt is not empty
          # The audience applies to the session token only: a refresh token issued before the project's JWT
          # Template set aud does not carry it, and is still valid for refreshing the session
          rt_jwt = response_body.fetch('refreshJwt', '')

          if !rt_jwt.empty?
            @logger.debug 'found refreshJwt in response body, adding to jwt_response'
            @logger.debug 'validating refreshJwt token...'
            jwt_response[REFRESH_SESSION_TOKEN_NAME] = validate_token(rt_jwt)
          else
            # Check cookies for refresh token
            refresh_cookie_found = false
            cookies.each do |cookie_name, cookie_value|
              if cookie_name == REFRESH_SESSION_COOKIE_NAME && !cookie_value.to_s.empty?
                @logger.debug "found refresh token in cookies with name #{cookie_name}, adding to jwt_response"
                jwt_response[REFRESH_SESSION_TOKEN_NAME] = validate_token(cookie_value)
                refresh_cookie_found = true
                break
              end
            end
            
            # If not found in cookies, check if refresh_token parameter was passed
            if !refresh_cookie_found && refresh_token && !refresh_token.to_s.empty?
              @logger.debug 'refresh token not found in cookies, but refresh_token was passed, adding to jwt_response'
              @logger.debug 'validating passed-in refresh token...'
              jwt_response[REFRESH_SESSION_TOKEN_NAME] = validate_token(refresh_token)
            end
          end

          # An access key exchange returns only a session token, so a refresh token is required for users only
          if user_jwt && jwt_response[REFRESH_SESSION_TOKEN_NAME].nil?
            @logger.debug "Error: Could not find refreshJwt in response body: #{response_body} / cookies: #{cookies} / passed in refresh_token ->#{refresh_token}<-"
            raise Descope::AuthException.new('Could not find refreshJwt in response body / cookies / passed in refresh_token', code: 500)
          end

          if jwt_response.empty?
            raise AuthException.new('Could not find sessionJwt in response body / cookies', code: 500)
          end

          jwt_response = adjust_properties(jwt_response, user_jwt)

          if user_jwt
            jwt_response[COOKIE_DATA_NAME] = {
              exp: response_body.fetch('cookieExpiration', 0),
              maxAge: response_body.fetch('cookieMaxAge', 0),
              domain: response_body.fetch('cookieDomain', ''),
              path: response_body.fetch('cookiePath', '/')
            }
          end

          jwt_response
        end

        def adjust_properties(jwt_response, user_jwt)
          # Save permissions, roles and tenants info from Session token or from refresh token on the json top level
          if jwt_response[SESSION_TOKEN_NAME]
            jwt_response['permissions'] = jwt_response[SESSION_TOKEN_NAME].fetch('permissions', [])
            jwt_response['roles'] = jwt_response[SESSION_TOKEN_NAME].fetch('roles', [])
            jwt_response['tenants'] = jwt_response[SESSION_TOKEN_NAME].fetch('tenants', {})
          elsif jwt_response[REFRESH_SESSION_TOKEN_NAME]
            jwt_response['permissions'] = jwt_response[REFRESH_SESSION_TOKEN_NAME].fetch('permissions', [])
            jwt_response['roles'] = jwt_response[REFRESH_SESSION_TOKEN_NAME].fetch('roles', [])
            jwt_response['tenants'] = jwt_response[REFRESH_SESSION_TOKEN_NAME].fetch('tenants', {})
          else
            jwt_response['permissions'] = jwt_response.fetch('permissions', [])
            jwt_response['roles'] = jwt_response.fetch('roles', [])
            jwt_response['tenants'] = jwt_response.fetch('tenants', {})
          end

          # Save the projectID also in the dict top level
          issuer =
            jwt_response.fetch(SESSION_TOKEN_NAME, {}).fetch('iss', nil) ||
            jwt_response.fetch(REFRESH_SESSION_TOKEN_NAME, {}).fetch('iss', nil) ||
            jwt_response.fetch('iss', '')

          jwt_response['projectId'] = issuer.split('/').last # support both url issuer and project ID issuer

          # dsub holds the original subject when a JWT Template overrides sub
          session_claims = jwt_response.fetch(SESSION_TOKEN_NAME, {})
          refresh_claims = jwt_response.fetch(REFRESH_SESSION_TOKEN_NAME, {})
          sub =
            session_claims['dsub'] || session_claims['sub'] ||
            refresh_claims['dsub'] || refresh_claims['sub'] ||
            jwt_response.fetch('sub', '')

          if user_jwt
            jwt_response['userId'] = sub # Save the userID also in the dict top level
          else
            jwt_response['keyId'] = sub # Save the AccessKeyID also in the dict top level
          end

          jwt_response
        end

        def jwt_get_unverified_header(token)
          begin
            decode_response = JWT.decode(token, nil, false)
          rescue JWT::DecodeError => e
            raise AuthException.new("Unable to parse token. #{e.message}", code: 500)
          end

          # The JWT.decode method returns an array where
          # the first element is the payload and the second element is the header.
          decode_response[1]
        end

        def fetch_public_keys
          response = token_validation_key(@project_id)
          unless response.is_a?(Hash) && response.key?('keys')
            raise AuthException.new("Unable to fetch public keys. #{response}", code: 500)
          end

          public_keys = {}
          response['keys'].each do |key|
            loaded_kid, pub_key, alg = validate_and_load_public_key(key)
            public_keys[loaded_kid] = [pub_key, alg]
          rescue AuthException => e
            @logger.debug "Skipping public key that failed to load: #{e.message}"
          end
          raise AuthException.new("Unable to fetch public keys. #{response}", code: 500) if public_keys.empty?

          # Read by the HTTP clients to ask for ML-DSA tokens only once this SDK can verify them
          @ml_dsa_key_cached = public_keys.each_value.any? { |(_, alg)| alg == ML_DSA_44 }
          @public_keys = public_keys.merge(static_public_keys)
        end

        # The user-provided public key, kept alongside fetched keys and never expired.
        def static_public_keys
          return {} if @public_key.nil?

          @static_public_keys ||= begin
            kid, pub_key, alg = validate_and_load_public_key(@public_key)
            { kid => [pub_key, alg] }
          end
        end

        # An unknown kid refetches the whole key set at most once per PUBLIC_KEYS_REFETCH_COOLDOWN since the last
        # successful fetch, so a failed fetch is retried on the next lookup. A cached kid refetches once the set is
        # older than PUBLIC_KEYS_TTL, skipping the fetch for PUBLIC_KEYS_REFETCH_COOLDOWN after a failed attempt.
        # On failure the last good key set is kept, but it is not used once older than PUBLIC_KEYS_MAX_STALE: a
        # lookup then fails unless a fetch succeeds, and fetches are spaced PUBLIC_KEYS_REFETCH_COOLDOWN after a
        # failed attempt. A caller that waited on @mlock while another caller fetched uses that fetch's outcome.
        # The static public key is never fetched or expired. Caller holds @mlock.
        def refresh_public_keys(kid, seen_fetches)
          @public_keys ||= {}
          if static_public_keys.key?(kid)
            @public_keys[kid] ||= static_public_keys[kid]
            return
          end

          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          fetched = @public_keys_fetched_at
          stale = fetched && now - fetched >= PUBLIC_KEYS_MAX_STALE
          attempt_public_keys_fetch(kid, now, fetched, stale) if seen_fetches == @public_keys_fetches
          error = @public_keys_fetch_error
          raise error if error && (@public_keys[kid].nil? || stale)
        end

        def attempt_public_keys_fetch(kid, now, fetched, stale)
          attempted = @public_keys_fetch_attempted_at
          retry_wait = attempted && now - attempted < PUBLIC_KEYS_REFETCH_COOLDOWN
          if stale
            raise AuthException.new('Unable to validate public key. Public key not found.', code: 500) if retry_wait
          elsif @public_keys[kid].nil?
            return if fetched && now - fetched < PUBLIC_KEYS_REFETCH_COOLDOWN
          elsif (fetched && now - fetched < PUBLIC_KEYS_TTL) || retry_wait
            return
          end

          @logger.debug 'fetching public keys'
          @public_keys_fetch_attempted_at = now
          begin
            fetch_public_keys
            @public_keys_fetched_at = now
            @public_keys_fetch_error = nil
          rescue StandardError => e
            @logger.warn "Unable to fetch public keys: #{e.message}"
            @public_keys_fetch_error = e
          end
          @public_keys_fetches = @public_keys_fetches.to_i + 1
        end

        # rubocop:disable Metrics/MethodLength, Metrics/AbcSize, Metrics/CyclomaticComplexity
        def validate_and_load_public_key(public_key)
          unless public_key.is_a?(String) || public_key.is_a?(Hash)
            raise AuthException.new(
              'Unable to load public key. Invalid public key error: (unknown type)',
              code: 500
            )
          end

          if public_key.is_a? String
            begin
              public_key = JSON.parse(public_key)
            rescue JSON::ParserError => e
              raise AuthException.new(
                "Unable to parse public key json, error: #{e.message}",
                code: 500
              )
            end
          end

          alg = public_key[ALGORITHM_KEY]
          if alg.nil?
            raise AuthException.new(
              'Unable to load public key. Missing property: alg',
              code: 500
            )
          end

          kid = public_key['kid']
          if kid.nil?
            raise AuthException.new(
              'Unable to load public key. Missing property: kid',
              code: 500
            )
          end

          # A symmetric key would let a token be signed with whatever the key holds
          if public_key['kty'] == 'oct'
            raise AuthException.new('Unable to load public key. Unsupported key type: oct', code: 500)
          end
          return [kid, load_ml_dsa_public_key(public_key), alg] if public_key['kty'] == 'AKP'

          begin
            # Load and validate public key
            [kid, JWT::JWK.new(public_key), alg]
          rescue JWT::JWKError => e
            raise AuthException.new(
              "Unable to load public key #{e.message}",
              code: 500
            )
          end
        end

        # An RFC 9964 AKP public key holds the raw ML-DSA public key, base64url encoded, in pub. It is read as
        # a DER SubjectPublicKeyInfo because OpenSSL::PKey.new_raw_public_key does not find ML-DSA in the
        # openssl gem bundled with Ruby 3.3.0 and 3.4.0, while PKey.read does.
        def load_ml_dsa_public_key(public_key)
          if public_key[ALGORITHM_KEY] != ML_DSA_44 || public_key.key?('priv')
            raise AuthException.new(
              "Unable to load public key. Unsupported AKP key alg: #{public_key[ALGORITHM_KEY]}",
              code: 500
            )
          end

          pub = JWT::Base64.url_decode(public_key['pub'].to_s)
          if pub.bytesize != ML_DSA_44_PUBLIC_KEY_BYTES
            raise AuthException.new('Unable to load public key. Invalid ML-DSA-44 public key length', code: 500)
          end

          OpenSSL::PKey.read(ML_DSA_44_SPKI_PREFIX + pub)
        rescue OpenSSL::PKey::PKeyError => e
          raise AuthException.new("Unable to load public key #{e.message}", code: 500)
        end

        def validate_refresh_token_provided(login_options, refresh_token)
          refresh_required = !login_options.nil? && (login_options[:mfa] || login_options[:stepup])
          refresh_missing = refresh_token.nil? || refresh_token.to_s.empty?

          return unless refresh_required && refresh_missing

          raise AuthException.new(
            'Missing refresh token for stepup/mfa',
            code: 400
          )
        end

        def compose_url(base, method)
          suffix = get_method_string(method)
          unless suffix
            raise AuthException.new(
              "Unable to compose url. Unknown delivery method: #{method}",
              code: 500
            )
          end
          "#{base}/#{suffix}"
        end

        def get_login_id_by_method(method: nil, user: {})
          login_id = {
            DeliveryMethod::WHATSAPP => ['whatsapp', user.fetch(:phone, '')],
            DeliveryMethod::SMS => ['phone', user.fetch(:phone, '')],
            DeliveryMethod::VOICE => ['phone', user.fetch(:phone, '')],
            DeliveryMethod::EMAIL => ['email', user.fetch(:email, '')]
          }[method]

          raise AuthException.new("Unknown delivery method: #{method}", code: 400) if login_id.nil?

          login_id
        end

        def adjust_and_verify_delivery_method(method, login_id, user)
          @logger.debug("adjust_and_verify_delivery_method:  method: #{method}, login_id: #{login_id}, user: #{user}")
          raise AuthException.new("Could not verify delivery method for method: #{method}", code: 400) if method.nil?
          raise AuthException.new('Could not verify delivery method without login_id', code: 400) if login_id.nil?

          unless user.is_a?(Hash)
            raise AuthException.new('Could not verify delivery method, user is not a Hash', code: 400)
          end

          case method
          when DeliveryMethod::EMAIL
            validate_email(login_id)
            @logger.debug("email: #{login_id} is valid")
            true
          when DeliveryMethod::SMS, DeliveryMethod::WHATSAPP, DeliveryMethod::VOICE
            validate_phone(method, login_id)
            @logger.debug("phone number (login_id): #{login_id} is valid")
            true
          else
            false
          end
        end

        def extract_masked_address(response, method)
          if [DeliveryMethod::SMS, DeliveryMethod::WHATSAPP, DeliveryMethod::VOICE].include?(method)
            response['maskedPhone']
          elsif method == DeliveryMethod::EMAIL
            response['maskedEmail']
          else
            ''
          end
        end

        def exchange_token(uri, code)
          raise Descope::ArgumentException.new("Code can't be empty", code: 400) if code.nil? || code.empty?

          res = post(uri, { code: code })
          generate_jwt_response(
            response_body: res,
            refresh_cookie: res['refreshJwt']
          )
        end
      end
    end
  end
end
