#################################################################
# HelloID-Conn-Prov-Target-Ysis-Permissions-Roles-GrantPermission
# PowerShell V2
#################################################################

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
            elseif (-not [string]::IsNullOrEmpty($errorDetailsObject.detail)) {
                $httpErrorObj.FriendlyMessage = "$($errorDetailsObject.detail)"
            }
        }
        catch {
            $httpErrorObj.FriendlyMessage = $httpErrorObj.ErrorDetails
        }
        Write-Output $httpErrorObj
    }
}
#endregion functions

# Begin
try {
    # Verify if [accountReference] has a value
    if ([string]::IsNullOrEmpty($($actionContext.References.Account))) {
        throw 'The account reference could not be found'
    }

    $permissionReference = $actionContext.References.Permission.Reference
    $ysisExtensionSchema = 'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'

    # Requesting authorization token
    $splatRequestToken = @{
        Uri     = "$($actionContext.Configuration.AuthUrl)/oauth/token"
        Method  = 'POST'
        Body    = @{
            client_id     = $($actionContext.Configuration.ClientID)
            client_secret = $($actionContext.Configuration.ClientSecret)
            scope         = 'scim'
            grant_type    = 'client_credentials'
            audience      = 'gerimedica-ext'
        }
        Verbose = $false
    }

    $responseAccessToken = Invoke-RestMethod @splatRequestToken

    $headers = [System.Collections.Generic.Dictionary[string, string]]::new()
    $headers.Add('Authorization', "Bearer $($responseAccessToken.access_token)")
    $headers.Add('Accept', 'application/json; charset=utf-8')
    $headers.Add('Content-Type', 'application/scim+json')

    Write-Information "Verifying if a Ysis account [$($actionContext.References.Account)] exists"
    try {
        $splatGetUserParams = @{
            Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users/$($actionContext.References.Account)"
            Method      = 'GET'
            Headers     = $headers
            ContentType = 'application/scim+json;charset=UTF-8'
            Verbose     = $false
        }
        $correlatedAccount = Invoke-RestMethod @splatGetUserParams
    }
    catch {
        if ($_.Exception.Response.StatusCode -eq 404) {
            $correlatedAccount = $null
        }
        else {
            throw $_
        }
    }

    if ($null -ne $correlatedAccount) {
        [array]$currentRoles = @($correlatedAccount.roles | Where-Object { -not [string]::IsNullOrEmpty($_.value) })
        [array]$currentRoleIds = @($currentRoles | ForEach-Object { $_.value })
        Write-Information "Pre: all assigned roles ($($currentRoles.Count)): $($currentRoles.displayName -join ', ')"

        if ($permissionReference -in $currentRoleIds) {
            $lifecycleProcess = 'AlreadyGranted'
        }
        else {
            $lifecycleProcess = 'GrantPermission'
        }
    }
    else {
        $lifecycleProcess = 'NotFound'
    }

    # Process
    switch ($lifecycleProcess) {
        'GrantPermission' {
            # Only the role to grant is sent (PATCH add). The other roles, the modules and the other attributes of the account are left untouched
            # The permissions are named 'Role: <displayName of the role>' in HelloID
            $body = [PSCustomObject]@{
                schemas    = @('urn:ietf:params:scim:api:messages:2.0:PatchOp')
                Operations = @(
                    [PSCustomObject]@{
                        op    = 'add'
                        path  = 'roles'
                        value = @(
                            [PSCustomObject]@{
                                value       = $permissionReference
                                displayName = "$($actionContext.PermissionDisplayName)" -replace '^Role: ', ''
                            }
                        )
                    }
                )
            }

            $splatPatchUserParams = @{
                Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users/$($actionContext.References.Account)"
                Method      = 'PATCH'
                Headers     = $headers
                Body        = ($body | ConvertTo-Json -Depth 10)
                ContentType = 'application/scim+json;charset=UTF-8'
                Verbose     = $false
            }

            if (-not($actionContext.DryRun -eq $true)) {
                Write-Information "Granting Ysis permission: [$($actionContext.PermissionDisplayName)] - [$permissionReference]"
                $null = Invoke-RestMethod @splatPatchUserParams
            }
            else {
                Write-Information "[DryRun] Grant Ysis permission: [$($actionContext.PermissionDisplayName)] - [$permissionReference], will be executed during enforcement"
                Write-Information "[DryRun] Will send: $($splatPatchUserParams.Body)"
            }

            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Grant permission [$($actionContext.PermissionDisplayName)] to account with Ysis Initials [$($correlatedAccount.$ysisExtensionSchema.ysisInitials)] was successful"
                    IsError = $false
                })
            break
        }

        'AlreadyGranted' {
            Write-Information "Role [$($actionContext.PermissionDisplayName)] is already assigned to account [$($actionContext.References.Account)]"
            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Grant permission [$($actionContext.PermissionDisplayName)] to account with Ysis Initials [$($correlatedAccount.$ysisExtensionSchema.ysisInitials)] was successful (already granted)"
                    IsError = $false
                })
            break
        }

        'NotFound' {
            Write-Information "Ysis account: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"
            $outputContext.Success = $false
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "Unable to grant permission [$($actionContext.PermissionDisplayName)]. Ysis account: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"
                    IsError = $true
                })
            break
        }
    }
}
catch {
    $outputContext.Success = $false
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-YsisError -ErrorObject $ex
        $auditMessage = "Could not grant Ysis permission [$($actionContext.PermissionDisplayName)] for account: [$($actionContext.References.Account)]. Error: $($errorObj.FriendlyMessage)"
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
    }
    else {
        $auditMessage = "Could not grant Ysis permission [$($actionContext.PermissionDisplayName)] for account: [$($actionContext.References.Account)]. Error: $($ex.Exception.Message)"
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    }
    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Message = $auditMessage
            IsError = $true
        })
}
