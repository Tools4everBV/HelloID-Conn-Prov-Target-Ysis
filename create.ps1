########################################
# HelloID-Conn-Prov-Target-Ysis-Create
# PowerShell V2
########################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

## Configuration
# Primary Contract Calculation foreach employment
$sortableEndDate = { if ([string]::IsNullOrEmpty($_.EndDate)) { [datetime]::MaxValue } else { $_.EndDate } }

$firstProperty = @{ Expression = { $_.ComputedIsActive }; Descending = $true }
$secondProperty = @{ Expression = { $_.Details.Fte }; Descending = $true }
$thirdProperty = @{ Expression = { $_.Details.HoursPerWeek }; Descending = $true }
$fourthProperty = @{ Expression = { $_.Details.Sequence }; Descending = $true }
$fifthProperty = @{ Expression = $sortableEndDate ; Descending = $true }
$sixthProperty = @{ Expression = { $_.StartDate }; Descending = $false }
$seventhProperty = @{ Expression = { $_.ExternalId }; Descending = $false }

# Priority Calculation Order (High priority -> Low priority)
$splatSortObject = @{
    Property = @(
        $firstProperty,
        $secondProperty,
        $thirdProperty,
        $fourthProperty,
        $fifthProperty,
        $sixthProperty,
        $seventhProperty)
}

$disciplineSearchField = "JobTitleId" # fieldname in CSV
$disciplineSearchValueKey = { $_.Title.ExternalId }

#region functions
function Resolve-YsisError {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject
    )
    process {
        $httpErrorObj = [PSCustomObject]@{
            ScriptLineNumber = $ErrorObject.InvocationInfo.ScriptLineNumber
            Line             = $ErrorObject.InvocationInfo.Line
            ErrorDetails     = $ErrorObject.Exception.Message
            FriendlyMessage  = $ErrorObject.Exception.Message
        }
        if (-not [string]::IsNullOrEmpty($ErrorObject.ErrorDetails.Message)) {
            $httpErrorObj.ErrorDetails = $ErrorObject.ErrorDetails.Message
        }
        elseif ($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException') {
            if ($null -ne $ErrorObject.Exception.Response) {
                $streamReaderResponse = [System.IO.StreamReader]::new($ErrorObject.Exception.Response.GetResponseStream()).ReadToEnd()
                if (-not [string]::IsNullOrEmpty($streamReaderResponse)) {
                    $convertedError = $streamReaderResponse | ConvertFrom-Json
                    $httpErrorObj.ErrorDetails = "Message: $($convertedError.error), description: $($convertedError.error_description)"
                    $httpErrorObj.FriendlyMessage = "$($convertedError.error), description: $($convertedError.error_description)"
                    $httpErrorObj.ErrorDetails = $streamReaderResponse
                }
            }
        }
        try {
            $errorDetailsObject = ($httpErrorObj.ErrorDetails | ConvertFrom-Json)
            if ($errorDetailsObject.PSObject.Properties.Name -contains 'scimType') {
                $httpErrorObj.ErrorDetails = "Message: $($errorDetailsObject.detail), type: $($errorDetailsObject.scimType)"
                $httpErrorObj.FriendlyMessage = "$($errorDetailsObject.detail), type: $($errorDetailsObject.scimType)"
            }
        }
        catch {
            $httpErrorObj.FriendlyMessage = $httpErrorObj.ErrorDetails
        }
        Write-Output $httpErrorObj
    }
}

function ConvertTo-YsisAccountPost {
    # Converts the HelloID account object to the complete Ysis (SCIM) account model, used for POST
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $Account
    )
    process {
        $exportTimelineEvents = $false
        if ($Account.PSObject.Properties.Name -contains 'exportTimelineEvents') {
            $exportTimelineEvents = $Account.exportTimelineEvents
        }

        $ysisAccount = [PSCustomObject]@{
            schemas                                                      = @(
                'urn:ietf:params:scim:schemas:core:2.0:User',
                'urn:ietf:params:scim:schemas:extension:ysis:2.0:User',
                'urn:ietf:params:scim:schemas:extension:enterprise:2.0:User'
            )
            userName                                                     = $Account.UserName
            # The account is created (or reactivated) blocked. It is activated by the enable action
            active                                                       = $false
            name                                                         = [PSCustomObject]@{
                givenName  = $Account.GivenName
                familyName = $Account.FamilyName
                infix      = $Account.Infix
            }
            gender                                                       = $Account.Gender
            emails                                                       = @(
                [PSCustomObject]@{
                    value   = $Account.Email
                    type    = 'work'
                    primary = $true
                }
            )
            phoneNumbers                                                 = @(
                [PSCustomObject]@{
                    value = $Account.WorkPhone
                    type  = 'work'
                },
                [PSCustomObject]@{
                    value = $Account.MobilePhone
                    type  = 'mobile'
                }
            )
            exportTimelineEvents                                         = $exportTimelineEvents
            roles                                                        = @()
            entitlements                                                 = @()
            'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'       = [PSCustomObject]@{
                ysisInitials = $Account.YsisInitials
                discipline   = $Account.Discipline
                agbCode      = $Account.AgbCode
                initials     = $Account.Initials
                bigNumber    = $Account.BigNumber
                position     = $Account.Position
                modules      = @()
            }
            'urn:ietf:params:scim:schemas:extension:enterprise:2.0:User' = [PSCustomObject]@{
                employeeNumber = $Account.EmployeeNumber
            }
            password                                                     = $Account.Password
        }

        Write-Output $ysisAccount
    }
}

function ConvertTo-YsisAccountPatch {
    # Converts the HelloID account object to a Ysis (SCIM) PatchOp body, used for PATCH
    # Only an operation is added for each field that is present on the HelloID account object
    # CurrentAccount (HelloID account object) is optional and used for values that must be sent along, like the other phone number
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $Account,

        [object]
        $CurrentAccount
    )
    process {
        $providedFields = @($Account.PSObject.Properties.Name)

        # HelloID field = SCIM path
        $pathMapping = [ordered]@{
            UserName             = 'userName'
            Active               = 'active'
            GivenName            = 'name.givenName'
            FamilyName           = 'name.familyName'
            Infix                = 'name.infix'
            Gender               = 'gender'
            exportTimelineEvents = 'exportTimelineEvents'
            YsisInitials         = 'urn:ietf:params:scim:schemas:extension:ysis:2.0:User:ysisInitials'
            Discipline           = 'urn:ietf:params:scim:schemas:extension:ysis:2.0:User:discipline'
            AgbCode              = 'urn:ietf:params:scim:schemas:extension:ysis:2.0:User:agbCode'
            Initials             = 'urn:ietf:params:scim:schemas:extension:ysis:2.0:User:initials'
            BigNumber            = 'urn:ietf:params:scim:schemas:extension:ysis:2.0:User:bigNumber'
            Position             = 'urn:ietf:params:scim:schemas:extension:ysis:2.0:User:position'
            EmployeeNumber       = 'urn:ietf:params:scim:schemas:extension:enterprise:2.0:User:employeeNumber'
            Password             = 'password'
        }

        $operations = [System.Collections.Generic.List[object]]::new()
        foreach ($field in $pathMapping.Keys) {
            if ($providedFields -contains $field) {
                $operations.Add([PSCustomObject]@{
                        op    = 'replace'
                        path  = $pathMapping[$field]
                        value = $Account.$field
                    })
            }
        }

        if ($providedFields -contains 'Email') {
            $operations.Add([PSCustomObject]@{
                    op    = 'replace'
                    path  = 'emails'
                    value = @(
                        [PSCustomObject]@{
                            value   = $Account.Email
                            type    = 'work'
                            primary = $true
                        }
                    )
                })
        }

        # phoneNumbers is replaced as a whole, so both phone numbers are always sent
        # A phone number that is not provided is taken from the current account
        if ($providedFields -contains 'WorkPhone' -or $providedFields -contains 'MobilePhone') {
            $workPhone = $CurrentAccount.WorkPhone
            if ($providedFields -contains 'WorkPhone') {
                $workPhone = $Account.WorkPhone
            }
            $mobilePhone = $CurrentAccount.MobilePhone
            if ($providedFields -contains 'MobilePhone') {
                $mobilePhone = $Account.MobilePhone
            }

            $operations.Add([PSCustomObject]@{
                    op    = 'replace'
                    path  = 'phoneNumbers'
                    value = @(
                        [PSCustomObject]@{
                            value = $workPhone
                            type  = 'work'
                        },
                        [PSCustomObject]@{
                            value = $mobilePhone
                            type  = 'mobile'
                        }
                    )
                })
        }

        $patchBody = [PSCustomObject]@{
            schemas    = @('urn:ietf:params:scim:api:messages:2.0:PatchOp')
            Operations = $operations.ToArray()
        }

        Write-Output $patchBody
    }
}

function ConvertTo-HelloIDAccount {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $YsisAccount
    )
    process {
        $helloIDAccount = [PSCustomObject]@{
            id                   = $YsisAccount.id
            UserName             = $YsisAccount.userName
            Active               = $YsisAccount.active
            GivenName            = $YsisAccount.name.givenName
            FamilyName           = $YsisAccount.name.familyName
            Infix                = $YsisAccount.name.infix
            Gender               = $YsisAccount.gender
            Email                = ($YsisAccount.emails | Select-Object -First 1).value
            WorkPhone            = ($YsisAccount.phoneNumbers | Where-Object { $_.type -eq 'work' } | Select-Object -First 1).value
            MobilePhone          = ($YsisAccount.phoneNumbers | Where-Object { $_.type -eq 'mobile' } | Select-Object -First 1).value
            # Returned as the text TRUE or FALSE, equal to the value in the field mapping
            exportTimelineEvents = if ($null -ne $YsisAccount.exportTimelineEvents) { "$($YsisAccount.exportTimelineEvents)".ToUpper() } else { $null }
            YsisInitials         = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.ysisInitials
            Discipline           = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.discipline
            AgbCode              = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.agbCode
            Initials             = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.initials
            BigNumber            = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.bigNumber
            Position             = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.position
            Archived             = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.archived
            EmployeeNumber       = $YsisAccount.'urn:ietf:params:scim:schemas:extension:enterprise:2.0:User'.employeeNumber
        }

        Write-Output $helloIDAccount
    }
}
#endregion functions


try {
    # Initial Assignments
    $outputContext.AccountReference = 'Currently not available'

    $actionMessage = 'determining primary contract'
    [array]$desiredContracts = $personContext.Person.Contracts | Where-Object { $_.Context.InConditions -eq $true -or $actionContext.DryRun -eq $true }
    if ($desiredContracts.Count -lt 1) {
        throw "No contracts are in scope for person [$($personContext.Person.DisplayName)]"
    }
    $primaryContract = $desiredContracts | Sort-Object @splatSortObject | Select-Object -First 1
    
    # Change primary title name to script calculated title name (only when Position is mapped)
    if ($actionContext.Data.PSObject.Properties.Name -contains 'Position') {
        $actionContext.Data.Position = $primaryContract.Title.Name
    }

    $actionMessage = 'retrieving discipline mapping'
    $disciplineSearchValue = ($primaryContract | Select-Object $disciplineSearchValueKey).$disciplineSearchValueKey
    $mapping = Import-Csv "$($actionContext.Configuration.MappingFile)" -Delimiter ";" -Encoding Default
    [array]$mappedObject = $mapping | Where-Object { $_.$disciplineSearchField -eq $disciplineSearchValue }

    if ($mappedObject.Count -eq 0) {
        throw "No entry found in discipline mapping for title [$($primaryContract.Title.Name)] with externalId [$disciplineSearchValue]"
    }
    if ($mappedObject.Count -gt 1) {
        throw "Multiple entries found in discipline mapping for title [$($primaryContract.Title.Name)] with externalId [$disciplineSearchValue]: [$($mappedObject.Discipline -join ', ')]"
    }
    $mappedDiscipline = $mappedObject[0].Discipline
    $actionContext.Data | Add-Member -NotePropertyName 'Discipline' -NotePropertyValue $mappedDiscipline -Force
    
    $actionMessage = 'retrieving access token'
    $splatRequestToken = @{
        Uri         = "$($actionContext.Configuration.AuthUrl)/oauth/token"
        Method      = 'POST'
        Body        = @{
            client_id     = $($actionContext.Configuration.ClientID)
            client_secret = $($actionContext.Configuration.ClientSecret)
            scope         = 'scim'
            grant_type    = 'client_credentials'
            audience      = 'gerimedica-ext'
        }
        Verbose     = $false
        ErrorAction = "Stop"
    }
    $responseAccessToken = Invoke-RestMethod @splatRequestToken

    $headers = [System.Collections.Generic.Dictionary[string, string]]::new()
    $headers.Add('Authorization', "Bearer $($responseAccessToken.access_token)")
    $headers.Add('Accept', 'application/json; charset=utf-8')
    $headers.Add('Content-Type', 'application/json')

    # Validate correlation configuration
    $actionMessage = 'verifying correlation configuration and properties'
    if ($actionContext.CorrelationConfiguration.Enabled) {
        $correlationField = $actionContext.CorrelationConfiguration.AccountField
        $correlationValue = $actionContext.CorrelationConfiguration.PersonFieldValue

        if ([string]::IsNullOrEmpty($($correlationField))) {
            throw 'Correlation is enabled but not configured correctly'
        }
        if ([string]::IsNullOrEmpty($($correlationValue))) {
            throw 'Correlation is enabled but [accountFieldValue] is empty. Please make sure it is correctly mapped'
        }

        if ($correlationField -ne 'EmployeeNumber') {
            throw 'This connector only support [EmployeeNumber] as correlation field'
        }  
    }
    else {
        throw "Configuration of correlation is mandatory."
    }


    # Query active and archived accounts at once, the archived property of the Ysis extension tells if the account must be reactivated
    $actionMessage = "querying Ysis account where [$($correlationField)] = [$($correlationValue)]"
    $encodedString = [System.Uri]::EscapeDataString($correlationValue)
    $splatParams = @{
        Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users?filter=urn:ietf:params:scim:schemas:extension:enterprise:2.0:User:employeeNumber%20eq%20%22$encodedString%22&includeArchived=true"
        Method      = 'GET'
        Headers     = $headers
        ContentType = 'application/json'
        Verbose     = $false
        ErrorAction = "Stop"
    }
    # The v3 endpoint returns a SCIM ListResponse, the accounts are in Resources
    $responseAccounts = Invoke-RestMethod @splatParams
    [array]$correlatedAccount = $responseAccounts.Resources

    Write-Information "Queried Ysis account where [$($correlationField)] = [$($correlationValue)]. Result: $($correlatedAccount | ConvertTo-Json -Depth 10)"

    $actionMessage = 'calculating lifecycle process'
    $lifecycleProcess = [System.Collections.Generic.List[string]]::new()
    if (($correlatedAccount | Measure-Object).Count -gt 1) {
        throw "Multiple accounts (including archived) found for person where $correlationField is: [$correlationValue]: [$($correlatedAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.ysisInitials -join ", ")]. To resolve: in Ysis, clear the employeeNumber of the accounts that should not be used, so only one account remains. Then retry the action."
    }
    elseif (($correlatedAccount | Measure-Object).Count -eq 1 -and "$($correlatedAccount[0].'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.archived)" -eq 'true') {
        # The account is reactivated with active = false. It is activated by the enable action
        $lifecycleProcess.Add('ReactivateAccount')
        if ($actionContext.Data.UserName -ne $correlatedAccount[0].userName) {
            $lifecycleProcess.Add('UpdateUserName')
        }
    }
    elseif (($correlatedAccount | Measure-Object).Count -eq 1) {
        $lifecycleProcess.Add('CorrelateAccount')
    }
    else {
        # The account is created with active = false. It is activated by the enable action
        $lifecycleProcess.Add('CreateAccount')
    }

    Write-Information "Calculated lifecycle process is [$($lifecycleProcess -join ', ')]"


    # Process
    foreach ($process in $lifecycleProcess) {
        switch ($process) {
            'CreateAccount' {
                $actionMessage = 'creating Ysis account'
                $ysisAccount = ConvertTo-YsisAccountPost -Account $actionContext.Data

                $splatCreateParams = @{
                    Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users"
                    Headers     = $headers
                    Method      = 'POST'
                    Body        = $ysisAccount | ConvertTo-Json -Depth 10
                    ContentType = 'application/scim+json;charset=UTF-8'
                    Verbose     = $false
                    ErrorAction = "Stop"
                }

                if (-not($actionContext.DryRun -eq $true)) {
                    $createdAccount = Invoke-RestMethod @splatCreateParams
                    $currentAccount = ConvertTo-HelloIDAccount -YsisAccount $createdAccount
                    if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
                        $outputContext.Data = $currentAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
                    }
                    $outputContext.AccountReference = $createdAccount.id
                }
                else {
                    Write-Information '[DryRun] Create Ysis account, will be executed during enforcement'
                }
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Message = "Create account was successful. AccountReference is: [$($outputContext.AccountReference)]"
                        IsError = $false
                    })
                break
            }

            'ReactivateAccount' {
                $actionMessage = 'reactivating Ysis account'
                # The discipline of a Ysis account can't be updated. If the discipline differs, the archived account can't be reactivated and a new Ysis account must be created
                $archivedDiscipline = $correlatedAccount[0].'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.discipline
                if ($archivedDiscipline -ne $mappedDiscipline) {
                    # The userName must be unique, including archived accounts. It only needs to be changed when it is not already equal to the Ysis initials
                    $archivedYsisInitials = $correlatedAccount[0].'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.ysisInitials
                    $resolveUserName = if ($correlatedAccount[0].userName -ne $archivedYsisInitials) { " and set its userName to [$archivedYsisInitials]" }
                    throw "Archived account [$($correlatedAccount[0].id)] with employeeNumber [$correlationValue] can't be reactivated, because the discipline differs (account: [$archivedDiscipline], mapping: [$mappedDiscipline]). The discipline of a Ysis account can't be updated, so a new Ysis account must be created. To resolve: in Ysis, clear the employeeNumber of account [$($correlatedAccount[0].id)]$resolveUserName. Then retry the action."
                }
                # YsisInitials can't be updated and must be reused to reactivate the Ysis account
                $actionContext.Data.YsisInitials = $correlatedAccount[0].'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.ysisInitials

                # Ysis overwrites all fields when reactivating. Fields that are not mapped keep the value of the archived account
                $reactivateAccount = ConvertTo-HelloIDAccount -YsisAccount $correlatedAccount[0]
                foreach ($property in $actionContext.Data.PSObject.Properties) {
                    $reactivateAccount | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value -Force
                }
                $ysisAccount = ConvertTo-YsisAccountPost -Account $reactivateAccount
          
                # UserName can be different and will be updated in the UpdateUserName process after reactivating
                $ysisAccount.UserName = $correlatedAccount[0].userName

                $splatReactivateParams = @{
                    Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users"
                    Headers     = $headers
                    Method      = 'POST'
                    Body        = $ysisAccount | ConvertTo-Json -Depth 10
                    ContentType = 'application/scim+json;charset=UTF-8'
                    Verbose     = $false
                    ErrorAction = "Stop"
                }

                if (-not($actionContext.DryRun -eq $true)) {
                    $reactivatedAccount = Invoke-RestMethod @splatReactivateParams
                    $currentAccount = ConvertTo-HelloIDAccount -YsisAccount $reactivatedAccount
                    if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
                        $outputContext.Data = $currentAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
                    }
                    $outputContext.AccountReference = $reactivatedAccount.id
                }
                else {
                    Write-Information '[DryRun] Reactivate Ysis account, will be executed during enforcement'
                }
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Message = "Reactivate account was successful. AccountReference is: [$($outputContext.AccountReference)]"
                        IsError = $false
                    })
                break
            }

            'UpdateUserName' {
                $actionMessage = 'updating username of Ysis account'
                $ysisAccount = ConvertTo-YsisAccountPatch -Account ([PSCustomObject]@{ UserName = $actionContext.Data.UserName }) -CurrentAccount $currentAccount

                $splatUpdateParams = @{
                    Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users/$($outputContext.AccountReference)"
                    Headers     = $headers
                    Method      = 'PATCH'
                    Body        = $ysisAccount | ConvertTo-Json -Depth 10
                    ContentType = 'application/scim+json;charset=UTF-8'
                    Verbose     = $false
                    ErrorAction = "Stop"
                }

                if (-not($actionContext.DryRun -eq $true)) {
                    $updatedAccount = Invoke-RestMethod @splatUpdateParams
                    $currentAccount = ConvertTo-HelloIDAccount -YsisAccount $updatedAccount
                    if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
                        $outputContext.Data = $currentAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
                    }
                }
                else {
                    Write-Information "[DryRun] Update of username for Ysis account [$($actionContext.Data.YsisInitials)], will be executed during enforcement"
                }
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'UpdateAccount'
                        Message = "Update of username from [$($correlatedAccount[0].userName)] to [$($actionContext.Data.UserName)] for account [$($actionContext.Data.YsisInitials)] was successful"
                        IsError = $false
                    })
                break
            }

            'CorrelateAccount' {
                $actionMessage = 'correlating Ysis account'
                if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
                    $outputContext.Data = ConvertTo-HelloIDAccount -YsisAccount $correlatedAccount[0] | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
                }
                $outputContext.AccountReference = $correlatedAccount[0].Id
                $outputContext.AccountCorrelated = $true
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'CorrelateAccount'
                        Message = "Correlated account: [$($outputContext.AccountReference)] on field: [$($correlationField)] with value: [$($correlationValue)]"
                        IsError = $false
                    })
                break
            }
        }
    }

    $outputContext.Success = $true
}
catch {
    $ex = $PSItem
    $outputContext.Success = $false
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-YsisError -ErrorObject $ex
        $warningMessage = "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
        $auditMessage = "Error $($actionMessage). Error: $($errorObj.FriendlyMessage)"
    }
    else {
        $warningMessage = "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
        $auditMessage = "Error $($actionMessage). Error: $($ex.Exception.Message)"
    }
    Write-Warning $warningMessage
    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Action  = "CreateAccount"
            Message = $auditMessage
            IsError = $true
        })
}
