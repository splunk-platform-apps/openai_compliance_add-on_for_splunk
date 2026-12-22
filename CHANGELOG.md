
# Changelog
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/) and this project adheres to [Semantic Versioning](http://semver.org/).

## [v1.4.0] - 2026-11-30

### Added
- Compliance Data Input: three new endpoints in the "Endpoint" dropdown - Workspace Plugins (`plugins`), Skills (`skills`) and Agent Skills (`agent-skills`).
- Support for list endpoints exposed as POST (Skills and Agent Skills) in addition to GET.
- Opaque `cursor` pagination alongside the existing `after` + `last_id`/`last_end_time` pagination.
- Normalization of `created_at` values that may be epoch numbers (Skills, Agent Skills) or ISO-8601 strings (Workspace Plugins) when assigning `_time` and tracking checkpoints.
## [v1.3.2] - 2026-12-03

### Fixed
- Compliance Logs Input: parse ISO-8601 timestamps with or without fractional seconds (fixes #34).

## [v1.3.1] - 2026-09-04

### Added
- New Icon.
- New inputs.conf and restmap.conf files.

### Fixed
- Assign the _time field with the corresponding date.

## [v1.3.0] - 2026-09-04

### Added
- Support for creating custom log categories by allowing users to add new categories not in the predefined list in the Compliance Logs Input.

### Fixed
- Checkpoint handling to prevent duplicate records by implementing event creation timestamp tracking for Users, Projects and GPTs.


## [v1.2.0] - 2026-05-28

### Added
- API base URL selection to account configuration to support FedRAMP environments.
- New AUTH_LOG option for the Compliance Logs Input.
- Automatic retry logic with exponential backoff for compliance log API requests.
- Connect/read timeouts to all outbound HTTP requests.

## [v1.1.0] - 2026-05-28

### Added
- Compliance Logs Input: New CONVERSATION_MESSAGE event type to support the updated OpenAI Compliance API.

### Changed
- Migration Required: Due to OpenAI API changes, conversation ingestion has been relocated from the Compliance Data Input to the Compliance Logs Input.
- Data Continuity: Users must create new inputs using the CONVERSATION_MESSAGE event type to continue receiving conversations data. New logs will be ingested under the sourcetype: `openai:compliance:conversation_message`.
- Verification & Troubleshooting: After installation, please verify that you are running version 1.1.0 by checking the add-on footer. If you encounter version-related errors, it is recommended to perform a clean install by removing the existing version before deploying the new one.

### Removed
- Compliance Data Input: Conversations option from the endpoints list.

## [v1.0.0] - 2026-03-09

### Added

- Initial release 🚀
