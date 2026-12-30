# Change Log

All notable changes to this project will be documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com), and this project adheres to [Semantic Versioning](https://semver.org).

## [4.0.0] - 2026-12-30

> [!WARNING]
> **Version 4.0.0 introduces breaking changes.** Existing implementations must:
> 1. Make sure Ysis supports SCIM API version v1.17 or higher. Version 4.0.0 does not work with older versions.
> 2. Replace all scripts.
> 3. Add the uniqueness check script (`uniquenessCheck.ps1`).
> 4. Import the new field mapping, or mark `YsisInitials` as unique and add the `Iteration` logic to its mapping. The create script no longer makes the Ysis initials unique.
> 5. Make sure each employee number is used by only one account in Ysis, including archived accounts.
> 6. Optionally add the permission scripts for groups (locations and wards).

### Added
- Reactivating an archived account in the create script (based on Ysis SCIM documentation v1.17)
- Uniqueness check script for the Ysis initials, including archived accounts
- Permission scripts for groups (locations and wards): permissions, grant, revoke and import
- Modules `ECD_CARE` and `ECD_ADMIN`
- Retry on `503` in the group import
- Dutch version of the discipline change notification

### Changed
- All scripts use the SCIM v3 endpoints
- Update, enable, disable and the module and role permission scripts use `PATCH` instead of `PUT`
- The update script only updates changed fields, including the username
- The generation of unique Ysis initials is moved from the create script to the field mapping (`Iteration`) and the uniqueness check script
- Accounts are created and reactivated disabled (`active = false`)
- The permission import scripts (modules, roles and groups) only return `PermissionReference` and `AccountReferences`. The module and role imports return each permission of an account directly with one account reference. The group import returns the members per group in batches of 500 account references
- The delete script always updates the username to the Ysis initials before archiving the account
- The account import returns only the fields of the field mapping that are marked for import (`ImportFields`) and uses the same `ConvertTo-HelloIDAccount` function as the other scripts
- The account, module and role imports return all accounts, also accounts without an employee number, and retrieve the accounts in pages of 100
- The number added to the Ysis initials when the nickname has no more characters always starts at 1
- Required fields are marked with `[Required]` in the field mapping descriptions
- `exportTimelineEvents` is mapped with the fixed value `FALSE` and returned by the scripts as the text `TRUE` or `FALSE`
- When reactivating an archived account, fields that are not mapped keep the value of the archived account
- The notification template is moved from `assets/ConditionalNotification.mjml` to `assets/discipline-change`
- The permission import scripts are renamed from `importPermission.ps1` to `import.ps1`
- `AuthUrl` is a dropdown with the production (default), acceptance and test URL

### Fixed
- The create and update scripts no longer fail when `Position` is not mapped

### Removed
- Module `MANAGEMENT`, this module is removed by Gerimedica
- Configuration setting `UpdateUsernameOnDelete`, the username is always updated before archiving

## [3.0.0] - 2026-12-17

> [!WARNING]
> **Version 3.0.0 introduces a breaking change in the authentication method with Ysis.**  
> The authentication is migrated from CAS to Auth0.

### Added
- `AuthUrl` configuration setting for the Ysis authentication URL
- Migration guide

### Changed
- New SCIM Authentication Method: tokens are requested from `/oauth/token` on `AuthUrl` with the audience `gerimedica-ext`

### Fixed
- Uniqueness error detection in create also matches the `ysisInitials` message text used before Ysis 1.16

## [2.1.1] - 2026-08-14

### Fixed

- Updated uniqueness error detection in create to match on SCIM `scimType` instead of specific error message text

## [2.1.0] - 2026-06-09

### Added
- Import scripts

### Changed
- Scripts for field mapping none support
- `Write-Verbose` to `Write-Information` 
- `$config` to `$actionContext.Configuration`
- `$person` to `$personContext.Person`

### Removed
- Debug toggle


## [2.0.4] - 2025-03-18

### Changed

- Fix: removed nested trycatch improved auditlogging

## [2.0.3] - 2024-07-30

### Fixed

- Fix audit log line in create

## [2.0.2] - 2024-07-24

### Added

- User scripts updated, adds permission scripts

### Fixed

- Fixes after implementation

## [2.0.1] - 2024-03-26

### Changed

- Feature changes after implementation

## [2.0.0] - 2024-02-06

This is the second release.

### Added

- New powershell connector

### Changed

- Changes after first implementation
- 
## [1.0.0] - 2023-10-16

This is the initial release.