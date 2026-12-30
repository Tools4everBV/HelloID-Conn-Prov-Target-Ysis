# HelloID-Conn-Prov-Target-Ysis

> [!WARNING]
> **Version 4.0.0 introduces breaking changes.**  
> The connector uses the Ysis SCIM v3 endpoints with `PATCH`, the uniqueness of the Ysis initials is moved to a uniqueness check script and archived accounts are reactivated.
> Existing implementations must import the new field mapping and add the uniqueness check script. See the [changelog](./CHANGELOG.md) for the upgrade steps.

> [!WARNING]
> **Version 3.0.0 introduced a breaking change in the authentication method with Ysis.**  
> The authentication is migrated from CAS to Auth0.
> For migration steps please follow the [migration guide](./MIGRATION.md).

> [!IMPORTANT]
> This repository contains the connector and configuration code only. The implementer is responsible to acquire the connection details such as username, password, certificate, etc. You might even need to sign a contract or agreement with the supplier before implementing this connector. Please contact the client's application manager to coordinate the connector requirements.

<p align="center">
  <img src="https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-Ysis/blob/main/Logo.png?raw=true">
</p>

## Table of contents

- [HelloID-Conn-Prov-Target-Ysis](#helloid-conn-prov-target-ysis)
  - [Table of contents](#table-of-contents)
  - [Introduction](#introduction)
  - [Supported features](#supported-features)
  - [Getting started](#getting-started)
    - [HelloID Icon URL](#helloid-icon-url)
    - [Requirements](#requirements)
    - [Connection settings](#connection-settings)
    - [Correlation configuration](#correlation-configuration)
    - [Field mapping](#field-mapping)
    - [Uniqueness check](#uniqueness-check)
    - [Account Reference](#account-reference)
    - [Permissions](#permissions)
  - [Remarks](#remarks)
    - [Concurrent actions](#concurrent-actions)
    - [`PATCH` method for all update actions](#patch-method-for-all-update-actions)
    - [The _update_ lifecycle action only updates changed fields](#the-update-lifecycle-action-only-updates-changed-fields)
    - [Archiving and reactivating an Ysis-account](#archiving-and-reactivating-an-ysis-account)
    - [Employee number must be unique in Ysis](#employee-number-must-be-unique-in-ysis)
    - [Username must be unique in Ysis](#username-must-be-unique-in-ysis)
    - [Groups: locations and wards](#groups-locations-and-wards)
    - [Conditional event for notification when discipline changes](#conditional-event-for-notification-when-discipline-changes)
    - [End date must be cleared](#end-date-must-be-cleared)
    - [If the emailaddress is changed, a notification is send to the end user](#if-the-emailaddress-is-changed-a-notification-is-send-to-the-end-user)
  - [Development resources](#development-resources)
    - [API endpoints](#api-endpoints)
    - [API documentation](#api-documentation)
  - [Getting help](#getting-help)
  - [HelloID Docs](#helloid-docs)

## Introduction

The HelloID-Conn-Prov-Target-Ysis is a target connector that creates and updates user accounts and manages the modules, roles and groups (locations and wards) of these accounts within Ysis. Ysis provides a set of SCIM based APIs that allow you to programmatically interact with its data.

The connector uses version 3 of the Ysis SCIM API (`/scim/v3`). For further details, refer to the Ysis SCIM documentation: [Ysis SCIM Documentation](https://apihelp.gerimedica.nl/category/scim/).

> [!IMPORTANT]
> Changing the discipline of an existing account is not supported. If a discipline change is attempted during the update life-cycle, a conditional event is triggered, sending an email notification to the Ysis administrator.
> - In Ysis each account is assigned a discipline that serves as the account type.
> - If a user requires a different or additional discipline, a new account must be created with the desired discipline. This process involves manual actions by the Ysis administrator.

## Supported features

The following features are available:

| Feature                               | Supported | Notes                                                                                |
| ------------------------------------- | --------- | ------------------------------------------------------------------------------------ |
| Account Lifecycle                     | ✅         | Create (including reactivating an archived account), Update, Enable, Disable, Delete |
| Permissions                           | ✅         | Retrieve, Grant, Revoke - Modules, Roles and Groups (locations and wards)            |
| Resources                             | ❌         | -                                                                                    |
| Uniqueness check                      | ✅         | Ysis initials, including archived accounts                                           |
| Entitlement Import: Accounts          | ✅         | All accounts, also without an employee number. Archived accounts are not imported    |
| Entitlement Import: Permissions       | ✅         | Modules, Roles and Groups                                                            |
| Governance Reconciliation Resolutions | ✅ ⚠️       | Discipline changes trigger notification                                              |

## Getting started

### HelloID Icon URL

The URL of the icon used for the HelloID Provisioning target system:

```
https://raw.githubusercontent.com/Tools4everBV/HelloID-Conn-Prov-Target-Ysis/refs/heads/main/Logo.png
```

### Requirements

- Ysis with SCIM API version v1.17 or higher (Ysis SCIM documentation v1.17). Version 4.0.0 of the connector uses the SCIM v3 endpoints, the reactivation of archived accounts and the groups (locations and wards) of this version
- A server with a local agent is required
- The outgoing IP address of the HelloID agent server must be whitelisted by GeriMedica
- A mapping between function and discipline is created
- The employee number is unique within the complete Ysis environment, including the archived accounts (see [Employee number must be unique in Ysis](#employee-number-must-be-unique-in-ysis))
- The uniqueness check script is configured and the field `YsisInitials` is marked as unique in the field mapping (see [Uniqueness check](#uniqueness-check))
- The end date for active accounts should be cleared (see [End date must be cleared](#end-date-must-be-cleared))
- The number of concurrent actions is set to 1, also with `PATCH` (see [Concurrent actions](#concurrent-actions))

> [!TIP]
> You can validate the outgoing IP address on the HelloID agent server with the following PowerShell script:
> ```powershell
> $ip = Invoke-RestMethod -uri "https://ipinfo.io/json" -method get
> Write-Information -Verbose "$($ip.ip)"
> ```

### Connection settings

The following settings are required to connect to the API.

| Setting      | Description                                                                                                                                                      |
| ------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ClientID     | The ClientId to connect to the Ysis API                                                                                                                          |
| ClientSecret | The ClientSecret to connect to the Ysis API                                                                                                                      |
| BaseUrl      | The URL to the Ysis environment. Production: https://company.ysis.nl. Acceptance: https://company.acceptatie2.ysis.nl. Test: https://company.acceptatie1.ysis.nl |
| AuthUrl      | The authentication URL of Ysis. Production: https://auth.ysis.nl. Acceptance: https://auth.acceptatie2.ysis.nl. Test: https://auth.acceptatie1.ysis.nl           |
| MappingFile  | The mapping between function and discipline                                                                                                                      |

### Correlation configuration

The correlation configuration is used to specify which properties will be used to match an existing account within Ysis to a person in HelloID. Correlation within Ysis is only possible on the attribute 'employeeNumber'.

| Setting                   | Value            |
| ------------------------- | ---------------- |
| Enable correlation        | `True`           |
| Person correlation field  | `ExternalId`     |
| Account correlation field | `EmployeeNumber` |

> [!TIP]
> The employee number must be correctly registered for users in Ysis for correlation to work.
> _For more information on correlation, please refer to our correlation [documentation](https://docs.helloid.com/en/provisioning/target-systems/powershell-v2-target-systems/correlation.html) pages_.

The _create_ lifecycle action searches the active and the archived accounts at once. An archived account is reactivated (see [Archiving and reactivating an Ysis-account](#archiving-and-reactivating-an-ysis-account)).

### Field mapping

The field mapping can be imported by using the [fieldMapping.json](./fieldMapping.json) file.

- `YsisInitials` is generated in the field mapping and must be marked as unique. When the value is not unique, HelloID raises the `Iteration` and the mapping generates the next value (the next characters of the nickname, followed by a number). The value is immutable in Ysis and therefore only mapped for _create_.
- `Discipline` is calculated in the scripts, based on the mapping file. It is mapped with the mapping mode `None`, so it is only returned to HelloID. This is used for the [notification when the discipline changes](#conditional-event-for-notification-when-discipline-changes).
- `Position` is overwritten in the scripts with the title of the primary contract that is calculated in the scripts.
- `exportTimelineEvents` is mapped with the fixed value `FALSE`. Ysis accepts the text `TRUE` or `FALSE` (uppercase). The scripts return the value of Ysis in the same format, so an unchanged value is not seen as a change.
- `AgbCode` and `BigNumber` are not mapped by default. Map them when the data is available in HelloID.

### Uniqueness check

The [uniquenessCheck.ps1](./uniquenessCheck.ps1) script checks if the generated Ysis initials are already in use in Ysis, including the archived accounts.

| Situation                                                             | Result                                                                   |
| --------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| The Ysis initials are not in use                                      | Unique                                                                   |
| In use by an account with another employee number                     | Not unique, HelloID generates the next value                             |
| In use by an account of the same employee with the same discipline    | Unique, the account is correlated or reactivated by the _create_ action  |
| In use by an account of the same employee with a different discipline | Error, the account cannot be reused. A manual action in Ysis is required |

The error for a different discipline applies to archived accounts and to accounts that are not archived. An existing account with a different discipline is therefore not correlated when it uses the generated Ysis initials.

### Account Reference

The account reference is populated with the `id` property from Ysis.

### Permissions

| Permission type | Scripts                                      | Description                                                                                      |
| --------------- | -------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| Modules         | [permissions/modules](./permissions/modules) | The Ysis modules of an account. The list of modules is defined in the permissions script         |
| Roles           | [permissions/roles](./permissions/roles)     | The default and custom roles of Ysis                                                             |
| Groups          | [permissions/groups](./permissions/groups)   | The locations and wards of Ysis. Every ward is available as a _linked_ and an _authorized_ group |

## Remarks

### Concurrent actions

> [!IMPORTANT]
> The number of concurrent actions must be set to 1, even though the connector uses `PATCH`.

As of version 4.0.0 a permission action only adds or removes a single module, role or group member (`PATCH`). Even so, Ysis does not handle simultaneous changes to the same account correctly: when several `PATCH` requests for one account are processed at the same time, Ysis returns `200` for all of them, but only one is applied. The other changes are lost without an error. Therefore the number of concurrent actions must be limited to 1.

### `PATCH` method for all update actions

All update actions use an `HTTP.PATCH` method. Only the attributes that must be changed are sent to Ysis:

- _Enable_ and _disable_ only change the attribute `active`.
- _Update_ only changes the fields that differ from the account in Ysis.
- Granting or revoking a module or role only adds or removes that module or role (`PATCH add` or `remove`). The other modules and roles of the account are left untouched.

### The _update_ lifecycle action only updates changed fields

The _update_ lifecycle action compares the fields of the field mapping with the account in Ysis and only updates the fields that are changed. Fields that are not in the field mapping, for example values that are managed manually in Ysis, are not touched.

- The username is updated when the mapped value differs from the username in Ysis. In versions before 4.0.0 the username was never updated.
- `YsisInitials` and `Discipline` are immutable in Ysis. An update of these fields is refused by Ysis.
- A password can only be set when creating an account.

### Archiving and reactivating an Ysis-account

When HelloID deletes an account, HelloID first updates the username to the Ysis initials and then archives the account in Ysis. The Ysis initials are always unique, so the old username (for example the email address) can be reused for a new account. An archived account is removed from all wards.

HelloID reactivates an archived account when a person receives the account entitlement again and an archived account with the same employee number is found. Ysis only reactivates an account when the username, the Ysis initials and the discipline are equal to those of the archived account. Therefore:

- The Ysis initials of the archived account are reused, the generated Ysis initials are ignored.
- Ysis overwrites all fields when reactivating. Fields that are not mapped (for example `AgbCode` or the phone numbers) keep the value of the archived account.
- The account is reactivated with the username of the archived account. After reactivating, the username is updated to the mapped username.
- When the discipline of the archived account differs from the mapped discipline, the account cannot be reactivated and the action fails. Because the employee number must be unique, a new account can only be created after the employee number of the archived account is cleared in Ysis.
- The account is reactivated disabled. It is enabled by the _enable_ lifecycle action.
- Ysis ignores the password when reactivating an account. The user keeps the password of the archived account.
- The modules, roles and ward assignments are not restored by Ysis.

### Employee number must be unique in Ysis

The employee number is used for correlation and for reactivating archived accounts. Each employee number may only be used by one account in the complete Ysis environment, including the archived accounts. When multiple (archived) accounts with the same employee number are found, the _create_ lifecycle action fails.

### Username must be unique in Ysis

The attribute Username must also be unique in Ysis (active, inactive, and archived).

### Groups: locations and wards

Locations and wards are available as groups. Every ward has two groups:

| Group                              | Meaning                                                                 |
| ---------------------------------- | ----------------------------------------------------------------------- |
| `<ward> (<location>) - linked`     | The user works on the ward. A linked user always has access to the ward |
| `<ward> (<location>) - authorized` | The user has access to the ward                                         |

- Granting an _authorized_ group turns on the setting `Autorisaties inperken per afdeling` for the user in Ysis. The user then only has access to the linked and authorized wards.
- Ysis processes a change of the members of a group asynchronously. A successful action in HelloID means that Ysis accepted the request. The change is applied a few seconds later.
- The rules of Ysis for wards apply. A change that Ysis refuses, for example removing the only doctor of a ward that has patients, is accepted by the API but not applied. HelloID cannot detect this.
- An account with the discipline `ADMINISTRATIVE` cannot be assigned to a ward. The grant action fails for these accounts.
- Groups cannot be created, renamed or deleted by HelloID. They are managed in Ysis.
- When the location and ward data is temporarily unavailable, Ysis responds with a `503`. The import script retries the request. For other actions, HelloID retries the action in the next run.

### Conditional event for notification when discipline changes

The discipline of an existing account cannot be changed. Set up a custom event on the field `Discipline`, with a notification to the Ysis administrator.

> [!TIP]
> The configuration steps and the Dutch and English email templates are available in [assets/discipline-change](./assets/discipline-change/README.md).

### End date must be cleared

Existing end dates must be cleared for [active] accounts. When HelloID manages the person card in Ysis, it is blocked on the contract's end date. The existing end date in Ysis cannot be modified via the Ysis web service. Ysis automatically blocks individuals whose end date has passed in Ysis, even if HelloID has reactivated the person.

### If the emailaddress is changed, a notification is send to the end user

> [!WARNING]
> If the value in the attribute Email is changed, Ysis sends an activation email to the end user. This also happens when only the case changes (for example `J.Jansen@` to `j.jansen@`), and also in the test environment.

## Development resources

### API endpoints

The HelloID connector uses the API endpoints listed in the table below.

| Endpoint                       | Method             | Description                                                                                      |
| ------------------------------ | ------------------ | ------------------------------------------------------------------------------------------------ |
| {AuthUrl}/oauth/token          | POST               | Generate an authorization token                                                                  |
| /gm/api/um/scim/v3/users       | GET, POST          | Search accounts (optionally including archived accounts), create or reactivate an account        |
| /gm/api/um/scim/v3/users/{id}  | GET, PATCH, DELETE | Get, update, enable, disable or archive an account; add or remove modules or roles of an account |
| /gm/api/um/scim/v3/roles       | GET                | Get role data; default roles and custom roles                                                    |
| /gm/api/um/scim/v3/Groups      | GET                | Get the groups (wards)                                                                           |
| /gm/api/um/scim/v3/Groups/{id} | GET, PATCH         | Get the members of a group; add or remove a member of a group                                    |

### API documentation

For more information on the Ysis API, please refer to the [Ysis SCIM Documentation](https://apihelp.gerimedica.nl/category/scim/).

## Getting help

> _For more information on how to configure a HelloID PowerShell connector, please refer to our [documentation](https://docs.helloid.com/en/provisioning/target-systems/powershell-v2-target-systems.html) pages_

## HelloID Docs

The official HelloID documentation can be found at: https://docs.helloid.com/
