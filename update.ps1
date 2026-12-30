########################################
# HelloID-Conn-Prov-Target-Ysis-Update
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
    $outputContext.AccountReference = $actionContext.References.Account

    $actionMessage = 'verifying account reference'
    if ([string]::IsNullOrEmpty($($actionContext.References.Account))) {
        throw 'The account reference could not be found'
    }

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
    # Discipline is immutable in Ysis, the mapped discipline is only returned to $outputContext.Data to detect a difference with $outputContext.PreviousData
    $mappedDiscipline = $mappedObject[0].Discipline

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

    $actionMessage = "querying Ysis account with accountReference [$($actionContext.References.Account)]"
    $splatParams = @{
        Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users/$($actionContext.References.Account)"
        Method      = 'GET'
        Headers     = $headers
        ContentType = 'application/json'
        Verbose     = $false
        ErrorAction = "Stop"
    }
    try {
        $correlatedAccount = Invoke-RestMethod @splatParams
    }
    catch {
        if ($_.Exception.Response.StatusCode -eq 404) {
            $correlatedAccount = $null
        }
        else {
            throw $_
        }
    }

    Write-Information "Queried Ysis account with accountReference [$($actionContext.References.Account)]. Result: $($correlatedAccount | ConvertTo-Json)"

    # Always compare the account against the current account in target system
    $actionMessage = 'calculating lifecycle process'
    if ($null -ne $correlatedAccount) {
        $correlatedAccount = ConvertTo-HelloIDAccount -YsisAccount $correlatedAccount
        if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
            $outputContext.PreviousData = $correlatedAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
        }

        $splatCompareProperties = @{
            ReferenceObject  = @($correlatedAccount.PSObject.Properties)
            DifferenceObject = @($actionContext.Data.PSObject.Properties)
        }
        # A field that is empty in both Ysis and HelloID is not a change. Ysis returns $null and HelloID an empty string, Compare-Object sees this as different
        $propertiesChanged = Compare-Object @splatCompareProperties -CaseSensitive -PassThru | Where-Object {
            $_.SideIndicator -eq '=>' -and
            -not ([string]::IsNullOrEmpty($_.Value) -and [string]::IsNullOrEmpty($correlatedAccount.$($_.Name)))
        }
        if ($propertiesChanged) {
            $lifecycleProcess = 'UpdateAccount'
        }
        else {
            $lifecycleProcess = 'NoChanges'
        }
    }
    else {
        $lifecycleProcess = 'NotFound'
    }

    Write-Information "Calculated lifecycle process is [$lifecycleProcess]"


    # Process
    switch ($lifecycleProcess) {
        'UpdateAccount' {
            $actionMessage = 'updating Ysis account'
            Write-Information "Account property(s) required to update: $($propertiesChanged.Name -join ', ')"

            # Only the changed properties are added to the PATCH body
            $changedAccount = [PSCustomObject]@{}
            foreach ($property in $propertiesChanged) {
                $changedAccount | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value
            }
            $ysisAccount = ConvertTo-YsisAccountPatch -Account $changedAccount -CurrentAccount $correlatedAccount

            $splatUpdateParams = @{
                Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users/$($actionContext.References.Account)"
                Headers     = $headers
                Method      = 'PATCH'
                Body        = $ysisAccount | ConvertTo-Json -Depth 10
                ContentType = 'application/scim+json;charset=UTF-8'
                Verbose     = $false
                ErrorAction = "Stop"
            }

            if (-not($actionContext.DryRun -eq $true)) {
                $correlatedAccount = ConvertTo-HelloIDAccount -YsisAccount (Invoke-RestMethod @splatUpdateParams)
            }
            else {
                Write-Information "[DryRun] Update Ysis account [$($correlatedAccount.YsisInitials)], will be executed during enforcement. Body: $($splatUpdateParams.Body)"
            }

            # Make sure to filter out arrays from $outputContext.Data (If this is not mapped to type Array in the fieldmapping). This is not supported by HelloID.
            if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
                $outputContext.Data = $correlatedAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
            }
            if ($outputContext.Data.PSObject.Properties.Name -contains 'Discipline') {
                $outputContext.Data.Discipline = $mappedDiscipline
            }
            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Update account was successful, Account property(s) updated: [$($propertiesChanged.Name -join ',')]"
                    IsError = $false
                })
            break
        }

        'NoChanges' {
            Write-Information "No changes to Ysis account with accountReference: [$($actionContext.References.Account)]"

            if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
                $outputContext.Data = $correlatedAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
            }
            if ($outputContext.Data.PSObject.Properties.Name -contains 'Discipline') {
                $outputContext.Data.Discipline = $mappedDiscipline
            }
            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = 'No changes will be made to the account during enforcement'
                    IsError = $false
                })
            break
        }

        'NotFound' {
            $outputContext.Success = $false
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Ysis account with accountReference [$($actionContext.References.Account)] could not be found, possibly indicating that it could be deleted. To create or correlate a new account, unmanage the account entitlement and rerun an enforcement"
                    IsError = $true
                })
            break
        }
    }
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
            Action  = "UpdateAccount"
            Message = $auditMessage
            IsError = $true
        })
}
