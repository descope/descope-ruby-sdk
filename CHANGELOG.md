# Change Log

## [2.0.0](https://github.com/descope/descope-ruby-sdk/compare/descope/v1.5.0...descope/v2.0.0) (2026-12-26)


### ⚠ BREAKING CHANGES

* **auth:** Passing `audience` now rejects session tokens whose `aud` claim is missing or does not match. `userId` and `keyId` now return the user or key ID instead of the project ID or issuer URL.

### Bug Fixes

* **auth:** enforce audience and read userId from sub ([7779624](https://github.com/descope/descope-ruby-sdk/commit/7779624e51987d6fe5cf440baf2a57d535b2f9ae))

## [1.5.0](https://github.com/descope/descope-ruby-sdk/compare/descope/v1.4.0...descope/v1.5.0) (2026-12-21)


### Features

* **license:** send x-descope-fga-license header on FGA and authz requests ([#276](https://github.com/descope/descope-ruby-sdk/issues/276)) ([59fb262](https://github.com/descope/descope-ruby-sdk/commit/59fb262e1b88ba931dab41d97f4ab59559ba14d9))


### Bug Fixes

* **sso:** send delete_sso_settings to the v1 path ([#279](https://github.com/descope/descope-ruby-sdk/issues/279)) ([1e07d81](https://github.com/descope/descope-ruby-sdk/commit/1e07d81d6911396dd17b83daa44b18e212f25c88))

## [1.4.0](https://github.com/descope/descope-ruby-sdk/compare/descope/v1.3.0...descope/v1.4.0) (2026-12-06)


### Features

* **sso:** fix SAML configure endpoints and support accepted audiences ([#264](https://github.com/descope/descope-ruby-sdk/issues/264)) ([3c7857d](https://github.com/descope/descope-ruby-sdk/commit/3c7857d32162212a0a4f75bfe7f6e0d5405187ea))
* verify ML-DSA-44 session tokens ([#269](https://github.com/descope/descope-ruby-sdk/issues/269)) ([9a2bd30](https://github.com/descope/descope-ruby-sdk/commit/9a2bd308407af50faf22b2d1d4207a9ab680f858))


### Bug Fixes

* **auth:** accept only session tokens in validate_session ([#267](https://github.com/descope/descope-ruby-sdk/issues/267)) ([1d91b3e](https://github.com/descope/descope-ruby-sdk/commit/1d91b3e067928a22b4430ed2bb2fa55b367ed526))
* **security:** honor skip_verify with a TLS warning and tighten cookie parsing ([#198](https://github.com/descope/descope-ruby-sdk/issues/198)) ([7ea63c6](https://github.com/descope/descope-ruby-sdk/commit/7ea63c613adac81ec6f5137d8b37520f75fc22bc))

## [1.3.0](https://github.com/descope/descope-ruby-sdk/compare/descope/v1.2.0...descope/v1.3.0) (2026-11-09)


### Bug Fixes

* **auth:** refresh cached signing keys and rate limit unknown kid refetch ([#250](https://github.com/descope/descope-ruby-sdk/issues/250)) ([72d586e](https://github.com/descope/descope-ruby-sdk/commit/72d586efd95fd899446ee48a4220a3a1fb7ce347))

## [1.2.0](https://github.com/descope/descope-ruby-sdk/compare/descope/v1.1.0...descope/v1.2.0) (2026-10-19)


### Features

* **auth:** support an auth management key for disabled auth methods ([#230](https://github.com/descope/descope-ruby-sdk/issues/230)) ([b746320](https://github.com/descope/descope-ruby-sdk/commit/b746320b1e69b53d0a75767e774f3ae1afbbced9))
* **enchantedlink:** add SMS support alongside the existing email routes ([#234](https://github.com/descope/descope-ruby-sdk/issues/234)) ([cc122b1](https://github.com/descope/descope-ruby-sdk/commit/cc122b13a87cb2a056f42321e586327cf03ef3fd))
* **lists:** add list_check_texts to check multiple texts in one call ([#244](https://github.com/descope/descope-ruby-sdk/issues/244)) ([2f62cde](https://github.com/descope/descope-ruby-sdk/commit/2f62cdeee6aa8e9f2891fe5a9e9f759eaab6f2bb))
* **management:** add missing management modules for go-sdk parity ([#209](https://github.com/descope/descope-ruby-sdk/issues/209)) ([17c34e0](https://github.com/descope/descope-ruby-sdk/commit/17c34e0059a50cab5a9839de9c476cbe3112cfe1))

## [1.1.0](https://github.com/descope/descope-ruby-sdk/compare/descope-v1.0.7...descope/v1.1.0) (2025-12-13)


### Features

* add release-please workflow for automated releases ([#157](https://github.com/descope/descope-ruby-sdk/issues/157)) ([5bbfb9b](https://github.com/descope/descope-ruby-sdk/commit/5bbfb9be77c753bd1c99060c92d3d1204ce6e803))


### Bug Fixes

* examples/ruby-on-rails-api/descope/Gemfile to reduce vulnerabilities ([#122](https://github.com/descope/descope-ruby-sdk/issues/122)) ([85e77ea](https://github.com/descope/descope-ruby-sdk/commit/85e77ea9a511f208e4818e7231c50416b58f9437))
* examples/ruby-on-rails-api/descope/Gemfile to reduce vulnerabilities ([#124](https://github.com/descope/descope-ruby-sdk/issues/124)) ([7fcd9f5](https://github.com/descope/descope-ruby-sdk/commit/7fcd9f5ed9e1af7c3adceca403da5585f0768eb9))
* Parse Set-Cookie headers directly to handle custom domain cookies when RestClient filtering fails ([#150](https://github.com/descope/descope-ruby-sdk/issues/150)) ([bb94536](https://github.com/descope/descope-ruby-sdk/commit/bb945368b76199df3bfa0dbd635756cd28dc2709))
* resolve integration test failures ([#162](https://github.com/descope/descope-ruby-sdk/issues/162)) ([ea880ea](https://github.com/descope/descope-ruby-sdk/commit/ea880ea91860ef67b97083a8e23c1580df95205b))
* unparallel tests ([#165](https://github.com/descope/descope-ruby-sdk/issues/165)) ([9a08c74](https://github.com/descope/descope-ruby-sdk/commit/9a08c74a7b8e5e02dc3816aa14b61a533d1c5962))


### Performance Improvements

* optimize test suite for parallel execution with 3-5x speedup ([#159](https://github.com/descope/descope-ruby-sdk/issues/159)) ([da42969](https://github.com/descope/descope-ruby-sdk/commit/da4296952c936d028d6655bf503fc6dca0e568bb))

## [1.0.4](https://github.com/descope/descope-ruby-sdk/compare/descope/v1.0.0...descope/v1.0.4) (2024-02-13)


### Miscellaneous Chores

* Descope Ruby SDK Initial Release. ([d045e0f](https://github.com/descope/descope-ruby-sdk/commit/d045e0fab482789c6579855b9af4d7e8b6928ab4))

## [1.0.0](https://github.com/descope/descope-ruby-sdk/compare/descope-v1.0.0...descope/v1.0.0) (2024-02-13)


### Features

* 1.0.0 first release. ([78eac70](https://github.com/descope/descope-ruby-sdk/commit/78eac70ed7c10cc11bf5ce7d1b5b75f6f7b7041b))


### Miscellaneous Chores

* release 1.0.0 ([2fddf84](https://github.com/descope/descope-ruby-sdk/commit/2fddf8499338ddddee2147de86899286a3bccde6))
* release 1.0.0 ([b77c6d2](https://github.com/descope/descope-ruby-sdk/commit/b77c6d28c691c3c924b4e862af4c2c5dbf78501c))
* release 1.0.0 ([cfbb56b](https://github.com/descope/descope-ruby-sdk/commit/cfbb56ba352b454e83cce796d3397e9a58e62617))
* release 1.0.0 ([c5fe6f7](https://github.com/descope/descope-ruby-sdk/commit/c5fe6f757a2a539e32a88665680448ce06d8354a))
* release 1.0.0 ([019e89d](https://github.com/descope/descope-ruby-sdk/commit/019e89d34a08b359f7953ca4a48cd03c93817d7f))
* release 1.0.0 ([3758c6b](https://github.com/descope/descope-ruby-sdk/commit/3758c6b99ef0992e6ed02d9eec092102680403e5))
* release 1.0.0 ([292a95e](https://github.com/descope/descope-ruby-sdk/commit/292a95e393c44b525a212da91de91736573e59f3))
* release 1.0.0 ([1a76df2](https://github.com/descope/descope-ruby-sdk/commit/1a76df21650ea34ac447381fb97da94bacf234d0))
* release 1.0.0 ([2d8450e](https://github.com/descope/descope-ruby-sdk/commit/2d8450e24a0b81196e083ddd588562a300bfa5f1))
* release 1.0.0 ([3dc5abc](https://github.com/descope/descope-ruby-sdk/commit/3dc5abc9e0f64e7b950b01e84098d6eccce649c3))
* release 1.0.0 ([1c25d9f](https://github.com/descope/descope-ruby-sdk/commit/1c25d9f07f7f2d34474db8e471e80bba70bf1ee4))
* release 1.0.0 ([9cf28fa](https://github.com/descope/descope-ruby-sdk/commit/9cf28fac2f1e2b0d026a1ecfd1103caa8feaf35d))
* release 1.0.0 ([08af782](https://github.com/descope/descope-ruby-sdk/commit/08af782c6915abcf2c3c6dcf02446951787ca290))
* release 1.0.0 ([bff65f5](https://github.com/descope/descope-ruby-sdk/commit/bff65f52b4f618e1b26c3a16639cfea0762dfcc7))

## [1.0.0](https://github.com/descope/descope-ruby-sdk/compare/descope-v1.0.0...descope/v1.0.0) (2024-02-13)


### Features

* 1.0.0 first release. ([78eac70](https://github.com/descope/descope-ruby-sdk/commit/78eac70ed7c10cc11bf5ce7d1b5b75f6f7b7041b))


### Miscellaneous Chores

* release 1.0.0 ([cfbb56b](https://github.com/descope/descope-ruby-sdk/commit/cfbb56ba352b454e83cce796d3397e9a58e62617))
* release 1.0.0 ([c5fe6f7](https://github.com/descope/descope-ruby-sdk/commit/c5fe6f757a2a539e32a88665680448ce06d8354a))
* release 1.0.0 ([019e89d](https://github.com/descope/descope-ruby-sdk/commit/019e89d34a08b359f7953ca4a48cd03c93817d7f))
* release 1.0.0 ([3758c6b](https://github.com/descope/descope-ruby-sdk/commit/3758c6b99ef0992e6ed02d9eec092102680403e5))
* release 1.0.0 ([292a95e](https://github.com/descope/descope-ruby-sdk/commit/292a95e393c44b525a212da91de91736573e59f3))
* release 1.0.0 ([1a76df2](https://github.com/descope/descope-ruby-sdk/commit/1a76df21650ea34ac447381fb97da94bacf234d0))
* release 1.0.0 ([2d8450e](https://github.com/descope/descope-ruby-sdk/commit/2d8450e24a0b81196e083ddd588562a300bfa5f1))
* release 1.0.0 ([3dc5abc](https://github.com/descope/descope-ruby-sdk/commit/3dc5abc9e0f64e7b950b01e84098d6eccce649c3))
* release 1.0.0 ([1c25d9f](https://github.com/descope/descope-ruby-sdk/commit/1c25d9f07f7f2d34474db8e471e80bba70bf1ee4))
* release 1.0.0 ([9cf28fa](https://github.com/descope/descope-ruby-sdk/commit/9cf28fac2f1e2b0d026a1ecfd1103caa8feaf35d))
* release 1.0.0 ([08af782](https://github.com/descope/descope-ruby-sdk/commit/08af782c6915abcf2c3c6dcf02446951787ca290))
* release 1.0.0 ([bff65f5](https://github.com/descope/descope-ruby-sdk/commit/bff65f52b4f618e1b26c3a16639cfea0762dfcc7))

## [1.0.0](https://github.com/descope/descope-ruby-sdk/compare/descope-v1.0.0...descope/v1.0.0) (2024-02-13)


### Features

* 1.0.0 first release. ([78eac70](https://github.com/descope/descope-ruby-sdk/commit/78eac70ed7c10cc11bf5ce7d1b5b75f6f7b7041b))


### Miscellaneous Chores

* release 1.0.0 ([292a95e](https://github.com/descope/descope-ruby-sdk/commit/292a95e393c44b525a212da91de91736573e59f3))
* release 1.0.0 ([1a76df2](https://github.com/descope/descope-ruby-sdk/commit/1a76df21650ea34ac447381fb97da94bacf234d0))
* release 1.0.0 ([2d8450e](https://github.com/descope/descope-ruby-sdk/commit/2d8450e24a0b81196e083ddd588562a300bfa5f1))
* release 1.0.0 ([3dc5abc](https://github.com/descope/descope-ruby-sdk/commit/3dc5abc9e0f64e7b950b01e84098d6eccce649c3))
* release 1.0.0 ([1c25d9f](https://github.com/descope/descope-ruby-sdk/commit/1c25d9f07f7f2d34474db8e471e80bba70bf1ee4))
* release 1.0.0 ([9cf28fa](https://github.com/descope/descope-ruby-sdk/commit/9cf28fac2f1e2b0d026a1ecfd1103caa8feaf35d))
* release 1.0.0 ([08af782](https://github.com/descope/descope-ruby-sdk/commit/08af782c6915abcf2c3c6dcf02446951787ca290))
* release 1.0.0 ([bff65f5](https://github.com/descope/descope-ruby-sdk/commit/bff65f52b4f618e1b26c3a16639cfea0762dfcc7))

## [1.0.0](https://github.com/descope/descope-ruby-sdk/compare/descope-v1.0.0...descope/v1.0.0) (2024-02-13)


### Features

* 1.0.0 first release. ([78eac70](https://github.com/descope/descope-ruby-sdk/commit/78eac70ed7c10cc11bf5ce7d1b5b75f6f7b7041b))


### Miscellaneous Chores

* release 1.0.0 ([bff65f5](https://github.com/descope/descope-ruby-sdk/commit/bff65f52b4f618e1b26c3a16639cfea0762dfcc7))

## [1.0.0]
- Initial release
