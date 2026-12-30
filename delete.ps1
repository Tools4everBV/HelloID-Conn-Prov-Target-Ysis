#################################################
# HelloID-Conn-Prov-Target-Ysis-Delete
# PowerShell V2
#################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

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

    $actionMessage = 'calculating lifecycle process'
    $lifecycleProcess = [System.Collections.Generic.List[string]]::new()
    if ($null -ne $correlatedAccount) {
        $correlatedAccount = ConvertTo-HelloIDAccount -YsisAccount $correlatedAccount
        if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
            $outputContext.PreviousData = $correlatedAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
            $outputContext.Data = $correlatedAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
        }

        # Update the username to the YsisInitials before deleting (archiving) the account, so the old username can be reused and the account can be reactivated
        if ($correlatedAccount.UserName -ne $correlatedAccount.YsisInitials) {
            $lifecycleProcess.Add('UpdateUserName')
        }
        $lifecycleProcess.Add('DeleteAccount')
    }
    else {
        $lifecycleProcess.Add('NotFound')
    }

    Write-Information "Calculated lifecycle process is [$($lifecycleProcess -join ', ')]"


    # Process
    foreach ($process in $lifecycleProcess) {
        switch ($process) {
            'UpdateUserName' {
                $actionMessage = 'updating username of Ysis account'
                $ysisAccount = ConvertTo-YsisAccountPatch -Account ([PSCustomObject]@{ UserName = $correlatedAccount.YsisInitials }) -CurrentAccount $correlatedAccount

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
                    $currentAccount = ConvertTo-HelloIDAccount -YsisAccount (Invoke-RestMethod @splatUpdateParams)
                    if (($outputContext.Data.PSObject.Properties | Measure-Object).Count -gt 0) {
                        $outputContext.Data = $currentAccount | Select-Object -Property @($outputContext.Data.PSObject.Properties.Name)
                    }
                }
                else {
                    Write-Information "[DryRun] Update of username for Ysis account [$($correlatedAccount.YsisInitials)], will be executed during enforcement"
                }
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'UpdateAccount'
                        Message = "Update of username from [$($correlatedAccount.UserName)] to [$($correlatedAccount.YsisInitials)] for account [$($correlatedAccount.YsisInitials)] was successful"
                        IsError = $false
                    })
                break
            }

            'DeleteAccount' {
                $actionMessage = 'deleting Ysis account'
                $splatDeleteParams = @{
                    Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users/$($actionContext.References.Account)"
                    Headers     = $headers
                    Method      = 'DELETE'
                    Verbose     = $false
                    ErrorAction = "Stop"
                }

                if (-not($actionContext.DryRun -eq $true)) {
                    $null = Invoke-RestMethod @splatDeleteParams
                }
                else {
                    Write-Information "[DryRun] Delete Ysis account [$($correlatedAccount.YsisInitials)], will be executed during enforcement"
                }
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'DeleteAccount'
                        Message = "Delete (archive) of account [$($correlatedAccount.YsisInitials)] was successful"
                        IsError = $false
                    })
                break
            }

            'NotFound' {
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'DeleteAccount'
                        Message = "Ysis account with accountReference [$($actionContext.References.Account)] could not be found, possibly indicating that it could be deleted. Skipped deleting account"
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
            Action  = "DeleteAccount"
            Message = $auditMessage
            IsError = $true
        })
}
