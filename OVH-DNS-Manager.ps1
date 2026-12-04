#requires -Version 5.1
# OVH DNS Manager - Windows PowerShell / PowerShell on Windows
# Copyright (C) 2026 https://github.com/Leproide
# Author: https://github.com/Leproide
# SPDX-License-Identifier: GPL-3.0-or-later
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the
# Free Software Foundation, either version 3 or (at your option) any later version.
# This program comes WITHOUT ANY WARRANTY. See LICENSE for details.

# Language: auto (Windows UI culture), it (Italian), en (English).
$OvhLanguage = 'auto'
$script:ItalianUI = if ($OvhLanguage -eq 'auto') {
    [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'it'
} else { $OvhLanguage -eq 'it' }
function Get-OvhText([string]$Italian, [string]$English) {
    if ($script:ItalianUI) { return $Italian }
    return $English
}

$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw (Get-OvhText 'È necessario Windows.' 'Windows is required.') }
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { throw (Get-OvhText 'Avvia PowerShell con l''opzione -STA.' 'Start PowerShell with the -STA option.') }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
if ($PSVersionTable.PSVersion.Major -eq 5) { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 }

# Windows Credential Manager: generic credentials, persisted for this user on this PC.
if (-not ('Leproide.OvhVault' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace Leproide {
 public static class OvhVault {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  private struct Credential {
   public uint Flags, Type;
   [MarshalAs(UnmanagedType.LPWStr)] public string TargetName;
   [MarshalAs(UnmanagedType.LPWStr)] public string Comment;
   public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
   public uint CredentialBlobSize;
   public IntPtr CredentialBlob;
   public uint Persist, AttributeCount;
   public IntPtr Attributes;
   [MarshalAs(UnmanagedType.LPWStr)] public string TargetAlias;
   [MarshalAs(UnmanagedType.LPWStr)] public string UserName;
  }
  public sealed class Profile { public string Id {get;set;} public string Name {get;set;} }
  [DllImport("advapi32.dll", EntryPoint="CredWriteW", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
  [return: MarshalAs(UnmanagedType.Bool)] private static extern bool WriteNative(ref Credential c, uint flags);
  [DllImport("advapi32.dll", EntryPoint="CredReadW", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
  [return: MarshalAs(UnmanagedType.Bool)] private static extern bool ReadNative(string target, uint type, uint flags, out IntPtr p);
  [DllImport("advapi32.dll", EntryPoint="CredEnumerateW", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
  [return: MarshalAs(UnmanagedType.Bool)] private static extern bool EnumerateNative(string filter, uint flags, out uint count, out IntPtr p);
  [DllImport("advapi32.dll", EntryPoint="CredDeleteW", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
  [return: MarshalAs(UnmanagedType.Bool)] private static extern bool DeleteNative(string target, uint type, uint flags);
  [DllImport("advapi32.dll", ExactSpelling=true)] private static extern void CredFree(IntPtr p);
  private const string Prefix = "Leproide/OVH-DNS-Manager/Profiles/";
  private const string DefaultTarget = "Leproide/OVH-DNS-Manager/Default";
  private static string Target(string id) { return Prefix + Guid.ParseExact(id,"N").ToString("N"); }
  private static void Put(string target, string name, string value) {
   byte[] bytes = Encoding.UTF8.GetBytes(value);
   IntPtr p = IntPtr.Zero;
   try {
    if(bytes.Length > 2560) throw new ArgumentException("Credential blob exceeds 2560 bytes.");
    p = Marshal.AllocHGlobal(bytes.Length);
    Marshal.Copy(bytes,0,p,bytes.Length);
    Credential c = new Credential { Type=1, TargetName=target, UserName=name, CredentialBlobSize=(uint)bytes.Length, CredentialBlob=p, Persist=2 };
    if(!WriteNative(ref c,0)) throw new Win32Exception(Marshal.GetLastWin32Error());
   } finally { if(p!=IntPtr.Zero) { for(int i=0;i<bytes.Length;i++) Marshal.WriteByte(p,i,0); Marshal.FreeHGlobal(p); } Array.Clear(bytes,0,bytes.Length); }
  }
  private static string Get(string target) {
   IntPtr p;
   if(!ReadNative(target,1,0,out p)) { int e=Marshal.GetLastWin32Error(); if(e==1168) return null; throw new Win32Exception(e); }
   try {
    Credential c=(Credential)Marshal.PtrToStructure(p,typeof(Credential));
    byte[] b=new byte[(int)c.CredentialBlobSize];
    try { if(b.Length>0) Marshal.Copy(c.CredentialBlob,b,0,b.Length); return Encoding.UTF8.GetString(b); }
    finally { Array.Clear(b,0,b.Length); }
   } finally { CredFree(p); }
  }
  private static void Remove(string target) { if(!DeleteNative(target,1,0)) { int e=Marshal.GetLastWin32Error(); if(e!=1168) throw new Win32Exception(e); } }
  public static Profile[] List() {
   uint count; IntPtr p; var result=new List<Profile>();
   if(!EnumerateNative(Prefix+"*",0,out count,out p)) { int e=Marshal.GetLastWin32Error(); if(e==1168) return result.ToArray(); throw new Win32Exception(e); }
   try {
    for(int i=0;i<count;i++) {
     IntPtr item=Marshal.ReadIntPtr(p,i*IntPtr.Size);
     Credential c=(Credential)Marshal.PtrToStructure(item,typeof(Credential));
     if(c.Type!=1 || c.TargetName==null || !c.TargetName.StartsWith(Prefix,StringComparison.OrdinalIgnoreCase)) continue;
     Guid g; if(!Guid.TryParseExact(c.TargetName.Substring(Prefix.Length),"N",out g)) continue;
     result.Add(new Profile { Id=g.ToString("N"), Name=c.UserName });
    }
    return result.ToArray();
   } finally { CredFree(p); }
  }
  public static void Save(string id,string name,string json) { Put(Target(id),name,json); }
  public static string Load(string id) { return Get(Target(id)); }
  public static void Delete(string id) { Remove(Target(id)); }
  public static string GetDefault() { return Get(DefaultTarget); }
  public static void SetDefault(string id) { if(String.IsNullOrEmpty(id)) Remove(DefaultTarget); else Put(DefaultTarget,"Default profile",Guid.ParseExact(id,"N").ToString("N")); }
 }
}
'@
}
$script:Endpoints = @{
    EU = 'https://eu.api.ovh.com/1.0'
    CA = 'https://ca.api.ovh.com/1.0'
    US = 'https://api.us.ovhcloud.com/1.0'
}
$script:ProfileList = @()
$script:DefaultId = $null
$script:ActiveProfile = $null

$script:Api = $null
$script:Credentials = $null
$script:ClockOffset = 0L
$script:Records = @()
$script:LoadedZone = $null
$script:Busy = $false
$script:Types = @('A','AAAA','CAA','CNAME','DKIM','DMARC','DNAME','LOC','MX','NAPTR','NS','PTR','SPF','SRV','SSHFP','TLSA','TXT')

function Invoke-Ovh {
    param([Parameter(Mandatory)][string]$Method,
          [Parameter(Mandatory)][string]$Path,
          [hashtable]$Body)
    if (-not $script:Credentials) { throw (Get-OvhText 'Connettersi prima a OVH.' 'Connect to OVH first.') }
    $method = $Method.ToUpperInvariant()
    $url = $script:Api + $Path
    $json = if ($null -ne $Body) { ConvertTo-Json -InputObject $Body -Depth 8 -Compress } else { '' }
    $timestamp = [string]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + $script:ClockOffset)
    $raw = @($script:Credentials.AS, $script:Credentials.CK, $method, $url, $json, $timestamp) -join '+'
    $sha = [Security.Cryptography.SHA1]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($raw))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    $headers = @{
        'X-Ovh-Application' = $script:Credentials.AK
        'X-Ovh-Consumer' = $script:Credentials.CK
        'X-Ovh-Timestamp' = $timestamp
        'X-Ovh-Signature' = '$1$' + $hash
    }
    $params = @{ Uri = $url; Method = $method; Headers = $headers; TimeoutSec = 30; MaximumRedirection = 0; ErrorAction = 'Stop' }
    if ($json.Length -gt 0) {
        $params.ContentType = 'application/json; charset=utf-8'
        $params.Body = [Text.Encoding]::UTF8.GetBytes($json)
    }
    try {
        # Invoke-RestMethod may return an entire array as one pipeline object.
        # Explicitly enumerate the response.
        $response = Invoke-RestMethod @params
        foreach ($item in $response) {
            if ($null -ne $item) { Write-Output $item }
        }
    }
    catch {
        $detail = $_.Exception.Message
        if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $detail += "`r`n" + $_.ErrorDetails.Message }
        throw "OVH $method ${Path}: $detail"
    }
}

function Get-ZonePath([string]$Zone) {
    if ([string]::IsNullOrWhiteSpace($Zone) -or $Zone -match '[\s/]') {
        throw (Get-OvhText 'Nome della zona DNS non valido: selezionare un singolo dominio.' 'Invalid DNS zone name: select a single domain.')
    }
    '/domain/zone/' + [Uri]::EscapeDataString($Zone)
}
function Get-SelectedZone { [string]$zoneBox.SelectedItem }
function Show-Error([string]$Message) {
    [void][Windows.Forms.MessageBox]::Show($form,$Message,'OVH DNS Manager','OK','Error')
}
function Show-Warning([string]$Message) {
    [void][Windows.Forms.MessageBox]::Show($form,$Message,'OVH DNS Manager','OK','Warning')
}
function Set-Status([string]$Message) { $status.Text = $Message; $status.Refresh() }
function Update-Controls {
    $hasZone = [bool]($script:Credentials -and (Get-SelectedZone))
    $loaded = $hasZone -and ($script:LoadedZone -eq (Get-SelectedZone))
    $connect.Enabled = -not $script:Busy
    $zoneBox.Enabled = (-not $script:Busy) -and [bool]$script:Credentials
    $reload.Enabled = (-not $script:Busy) -and $hasZone
    $publish.Enabled = (-not $script:Busy) -and $hasZone
    $backupZone.Enabled = (-not $script:Busy) -and $hasZone
    $restoreZone.Enabled = (-not $script:Busy) -and $hasZone
    $backupAll.Enabled = (-not $script:Busy) -and [bool]$script:Credentials -and ($zoneBox.Items.Count -gt 0)
    $add.Enabled = (-not $script:Busy) -and $loaded
    $delete.Enabled = (-not $script:Busy) -and $loaded -and ($grid.SelectedRows.Count -eq 1)
    $editRecord.Enabled = $delete.Enabled
    $search.Enabled = (-not $script:Busy) -and $loaded
    $grid.Enabled = -not $script:Busy
    $hasProfile = $profileBox.SelectedIndex -ge 0
    $profileBox.Enabled = -not $script:Busy
    $connect.Enabled = (-not $script:Busy) -and $hasProfile
    $newProfile.Enabled = $temporaryProfile.Enabled = -not $script:Busy
    $editProfile.Enabled = $deleteProfile.Enabled = $defaultProfile.Enabled = (-not $script:Busy) -and $hasProfile
    $disconnect.Enabled = (-not $script:Busy) -and [bool]$script:Credentials
    $selected = Get-SelectedProfile
    $defaultProfile.Text = if ($selected -and $selected.Id -eq $script:DefaultId) { Get-OvhText 'Togli predef.' 'Clear default' } else { Get-OvhText 'Predefinito' 'Set default' }
    $form.UseWaitCursor = $script:Busy
}
function Invoke-Busy([scriptblock]$Action) {
    if ($script:Busy) { return }
    $script:Busy = $true
    Update-Controls
    try { & $Action }
    catch { Set-Status (Get-OvhText 'Operazione non riuscita.' 'Operation failed.'); Show-Error $_.Exception.Message }
    finally { $script:Busy = $false; Update-Controls }
}
function Update-Grid {
    $needle = $search.Text.Trim()
    $grid.Rows.Clear()
    foreach ($r in $script:Records) {
        $hostName = if ([string]::IsNullOrEmpty($r.subDomain)) { '@' } else { [string]$r.subDomain }
        $ttl = [int]$r.ttl
        $haystack = "$($r.id) $hostName $($r.fieldType) $($r.target) $ttl"
        if ($needle -and $haystack.IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
        $values = [object[]]@([long]$r.id, $hostName, [string]$r.fieldType, [string]$r.target, $ttl)
        $index = $grid.Rows.Add($values)
        $grid.Rows[$index].Tag = $r
    }
    $grid.ClearSelection()
    Set-Status ((Get-OvhText "{0} record visualizzati / {1} totali - {2}" "{0} records displayed / {1} total - {2}") -f $grid.Rows.Count,$script:Records.Count,(Get-SelectedZone))
    Update-Controls
}
function Read-ZoneRecords {
    $zone = Get-SelectedZone
    if (-not $zone) { return }
    $script:LoadedZone = $null
    $script:Records = @()
    $grid.Rows.Clear()
    Set-Status (Get-OvhText "Caricamento record di $zone ..." "Loading records for $zone ...")
    $path = Get-ZonePath $zone
    $ids = @(Invoke-Ovh GET "$path/record" | ForEach-Object {
        foreach ($recordId in $_) {
            if ($null -ne $recordId) { [long]$recordId }
        }
    })
    $records = [Collections.Generic.List[object]]::new()
    $i = 0
    foreach ($id in $ids) {
        $record = Invoke-Ovh GET "$path/record/$id"
        if ($null -eq $record) { throw (Get-OvhText "Risposta vuota per il record $id." "Empty response for record $id.") }
        $records.Add($record)
        $i++
        if ($i % 5 -eq 0) { Set-Status (Get-OvhText "Caricamento $zone : $i / $($ids.Count)" "Loading $zone : $i / $($ids.Count)") }
    }
    $script:Records = @($records.ToArray() | Sort-Object subDomain,fieldType,target)
    $script:LoadedZone = $zone
    Update-Grid
}
# Export the native OVH zone file, not just the records displayed in the grid.
# Requires GET /domain/zone/*/export in the API token permissions.
function Export-ZoneBackup([string]$Zone,[string]$Directory) {
    $path = Get-ZonePath $Zone
    $content = Invoke-Ovh GET "$path/export"
    if ($content -isnot [string] -or [string]::IsNullOrWhiteSpace($content)) {
        throw (Get-OvhText "OVH non ha restituito un file di zona valido per $Zone." "OVH did not return a valid zone file for $Zone.")
    }
    if ($Zone.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or $Zone -in @('.','..')) {
        throw (Get-OvhText "Nome file non valido per la zona $Zone." "Invalid file name for zone $Zone.")
    }
    $file = Join-Path $Directory ($Zone + '.zone')
    # UTF-8 without BOM; CreateNew prevents overwriting an existing backup.
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($content)
    $stream = [IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length) }
    catch {
        $stream.Dispose()
        Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
        throw
    }
    finally { $stream.Dispose() }
    return $file
}
function Start-ZoneBackup([string[]]$Zones) {
    if ($Zones.Count -eq 0) { return }
    $picker = New-Object Windows.Forms.FolderBrowserDialog
    $picker.Description = (Get-OvhText 'Seleziona la cartella di destinazione dei backup DNS.' 'Select the destination folder for DNS backups.')
    $picker.ShowNewFolderButton = $true
    $picker.SelectedPath = [Environment]::GetFolderPath('MyDocuments')
    try {
        if ($picker.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
        $destination = $picker.SelectedPath
    } finally { $picker.Dispose() }
    Invoke-Busy {
        $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff'
        $directory = Join-Path $destination "OVH-DNS-Backup_$stamp"
        if (Test-Path -LiteralPath $directory) {
            $directory += '_' + [Guid]::NewGuid().ToString('N').Substring(0,8)
        }
        [void](New-Item -ItemType Directory -Path $directory -ErrorAction Stop)
        $saved = 0
        $failures = [Collections.Generic.List[string]]::new()
        foreach ($zoneName in $Zones) {
            Set-Status (Get-OvhText "Backup di $zoneName ..." "Backing up $zoneName ...")
            try {
                [void](Export-ZoneBackup -Zone $zoneName -Directory $directory)
                $saved++
            } catch {
                $failures.Add("${zoneName}: $($_.Exception.Message)")
            }
        }
        $summary = (Get-OvhText "Backup completati: $saved / $($Zones.Count).`r`n`r`nCartella: $directory" "Backups completed: $saved / $($Zones.Count).`r`n`r`nFolder: $directory")
        if ($failures.Count -gt 0) {
            Set-Status (Get-OvhText "Backup incompleto: $saved / $($Zones.Count) zone esportate." "Incomplete backup: $saved / $($Zones.Count) zones exported.")
            $details = $failures -join "`r`n`r`n"
            [IO.File]::WriteAllText((Join-Path $directory (Get-OvhText 'ERRORI.txt' 'ERRORS.txt')),$details,[Text.UTF8Encoding]::new($false))
            Show-Warning ($summary + (Get-OvhText "`r`n`r`nErrori:`r`n" "`r`n`r`nErrors:`r`n") + $details + (Get-OvhText "`r`n`r`nVerifica il permesso GET /domain/zone/*/export se OVH nega l'accesso." "`r`n`r`nCheck the GET /domain/zone/*/export permission if OVH denies access."))
        } else {
            Set-Status (Get-OvhText "Backup completato: $saved zone esportate." "Backup completed: $saved zones exported.")
            [void][Windows.Forms.MessageBox]::Show($form,$summary,(Get-OvhText 'Backup DNS' 'DNS Backup'),'OK','Information')
        }
    }
}
# Native zone import is asynchronous. Never publish before the task is done.
function Wait-ZoneImport([string]$Zone,[object]$Task) {
    if ($null -eq $Task -or $null -eq $Task.id -or [string]$Task.id -notmatch '^\d+$') {
        throw (Get-OvhText 'OVH non ha restituito un ID task valido. Esito incerto: controllare il pannello OVH prima di riprovare.' 'OVH did not return a valid task ID. Outcome uncertain: check the OVH control panel before retrying.')
    }
    $taskId = [long]$Task.id
    $path = Get-ZonePath $Zone
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $state = ([string]$Task.status).ToLowerInvariant()
        Set-Status (Get-OvhText "Ripristino $Zone - task $taskId : $state" "Restoring $Zone - task $taskId : $state")
        switch ($state) {
            'done' { return }
            { $_ -in @('error','problem','cancelled') } {
                throw (Get-OvhText "Task OVH $taskId terminato con stato $state : $($Task.comment)" "OVH task $taskId ended with status $state : $($Task.comment)")
            }
        }
        if ($timer.Elapsed.TotalSeconds -ge 180) {
            throw (Get-OvhText "Timeout monitoraggio task $taskId. Il task potrebbe essere ancora in corso. Controllare il pannello OVH; non ripetere l'importazione." "Task $taskId monitoring timed out. The task may still be running. Check the OVH control panel; do not repeat the import.")
        }
        Start-Sleep -Seconds 3
        try { $Task = Invoke-Ovh GET "$path/task/$taskId" }
        catch { throw (Get-OvhText "Impossibile verificare il task $taskId. Non ripetere l'importazione prima di controllarne lo stato. $($_.Exception.Message)" "Unable to check task $taskId. Do not repeat the import before checking its status. $($_.Exception.Message)") }
    }
}
function Start-ZoneRestore([string]$Zone) {
    if (-not $Zone) { return }
    $picker = New-Object Windows.Forms.OpenFileDialog
    $picker.Title = (Get-OvhText "Seleziona il backup di $Zone" "Select the backup for $Zone")
    $picker.Filter = (Get-OvhText 'Backup DNS OVH (*.zone)|*.zone' 'OVH DNS backup (*.zone)|*.zone')
    $picker.FileName = "$Zone.zone"
    $picker.CheckFileExists = $true
    $picker.Multiselect = $false
    try {
        if ($picker.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
        $source = $picker.FileName
    } finally { $picker.Dispose() }
    try {
        # Only restore files with the name produced by Export-ZoneBackup.
        if ([IO.Path]::GetFileName($source) -ine "$Zone.zone") {
            throw (Get-OvhText "Il file deve chiamarsi $Zone.zone. Seleziona il backup del dominio corretto." "The file must be named $Zone.zone. Select the backup for the correct domain.")
        }
        $content = [IO.File]::ReadAllText($source,[Text.UTF8Encoding]::new($false,$true))
        if ([string]::IsNullOrWhiteSpace($content)) { throw (Get-OvhText 'Il file di backup è vuoto.' 'The backup file is empty.') }
        # When present, check the initial explicit origin against the selected zone.
        $origin = [regex]::Match($content,'(?im)^\s*\$ORIGIN[ \t]+([^\s;]+)')
        if ($origin.Success -and $origin.Groups[1].Value.TrimEnd('.') -ine $Zone) {
            throw (Get-OvhText "Il file dichiara una zona diversa: $($origin.Groups[1].Value). Ripristino bloccato." "The file declares a different zone: $($origin.Groups[1].Value). Restore blocked.")
        }
    } catch { Show-Error $_.Exception.Message; return }
    $message = (Get-OvhText "ATTENZIONE: verranno sostituiti i record della zona $Zone con quelli del file selezionato.`r`n`r`nFile: $source`r`n`r`nPrima di procedere verrà salvato un backup della zona attuale in una sottocartella accanto al file selezionato.`r`n`r`nConfermi il ripristino dell'intera zona?" "WARNING: the records in zone $Zone will be replaced with those from the selected file.`r`n`r`nFile: $source`r`n`r`nA backup of the current zone will be saved in a subfolder next to the selected file before proceeding.`r`n`r`nRestore the entire zone?")
    $answer = [Windows.Forms.MessageBox]::Show($form,$message,(Get-OvhText 'Conferma ripristino DNS' 'Confirm DNS restore'),'YesNo','Warning','Button2')
    if ($answer -ne [Windows.Forms.DialogResult]::Yes) { return }
    Invoke-Busy {
        $path = Get-ZonePath $Zone
        $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff'
        $directory = Join-Path ([IO.Path]::GetDirectoryName($source)) "OVH-DNS-PreRestore_$stamp"
        if (Test-Path -LiteralPath $directory) { $directory += '_' + [Guid]::NewGuid().ToString('N').Substring(0,8) }
        Set-Status (Get-OvhText "Backup preventivo di $Zone ..." "Backing up $Zone before restore ...")
        try {
            [void](New-Item -ItemType Directory -Path $directory -ErrorAction Stop)
            $backup = Export-ZoneBackup -Zone $Zone -Directory $directory
        } catch { throw (Get-OvhText "Backup preventivo non riuscito: ripristino annullato senza inviare modifiche a OVH.`r`n$($_.Exception.Message)" "Pre-restore backup failed: restore cancelled without sending changes to OVH.`r`n$($_.Exception.Message)") }
        # Old record IDs may become invalid after import.
        $script:LoadedZone = $null
        $script:Records = @()
        $grid.Rows.Clear()
        try {
            Set-Status (Get-OvhText "Importazione di $Zone ..." "Importing $Zone ...")
            $task = Invoke-Ovh POST "$path/import" -Body @{ zoneFile = $content }
            Wait-ZoneImport -Zone $Zone -Task $task
        } catch {
            throw (Get-OvhText "Ripristino non confermato. Controlla lo stato su OVH prima di riprovare o pubblicare.`r`n`r`nBackup preventivo: $backup`r`n`r`n$($_.Exception.Message)" "Restore not confirmed. Check the status in OVH before retrying or publishing.`r`n`r`nPre-restore backup: $backup`r`n`r`n$($_.Exception.Message)")
        }
        try {
            Set-Status (Get-OvhText "Pubblicazione di $Zone ..." "Publishing $Zone ...")
            [void](Invoke-Ovh POST "$path/refresh")
        } catch {
            Set-Status (Get-OvhText 'Importazione completata; pubblicazione non confermata.' 'Import completed; publication not confirmed.')
            Show-Warning (Get-OvhText "Importazione completata, ma richiesta di pubblicazione fallita. Verifica lo stato e usa Forza pubblicazione se necessario, senza ripetere l'importazione.`r`n`r`nBackup preventivo: $backup`r`n`r`n$($_.Exception.Message)" "Import completed, but publication request failed. Check the status and use Force publish if needed, without repeating the import.`r`n`r`nPre-restore backup: $backup`r`n`r`n$($_.Exception.Message)")
            return
        }
        try { Read-ZoneRecords }
        catch {
            Set-Status (Get-OvhText 'Ripristino completato; lettura record fallita.' 'Restore completed; record loading failed.')
            Show-Warning (Get-OvhText "Importazione completata e pubblicazione richiesta. Usa Ricarica per aggiornare la tabella.`r`n`r`nBackup preventivo: $backup`r`n`r`n$($_.Exception.Message)" "Import completed and publication requested. Use Reload to update the table.`r`n`r`nPre-restore backup: $backup`r`n`r`n$($_.Exception.Message)")
            return
        }
        [void][Windows.Forms.MessageBox]::Show($form,(Get-OvhText "Ripristino completato per $Zone. Pubblicazione richiesta a OVH.`r`n`r`nBackup preventivo: $backup" "Restore completed for $Zone. Publication requested from OVH.`r`n`r`nPre-restore backup: $backup"),(Get-OvhText 'Ripristino DNS' 'DNS Restore'),'OK','Information')
    }
}

function Publish-And-Reload([string]$Zone) {
    $path = Get-ZonePath $Zone
    try {
        Set-Status (Get-OvhText "Pubblicazione di $Zone ..." "Publishing $Zone ...")
        [void](Invoke-Ovh POST "$path/refresh")
    } catch {
        Show-Warning ((Get-OvhText "La modifica è stata accettata, ma la pubblicazione è fallita. Usa Forza pubblicazione per riprovare, senza ripetere la modifica.`r`n`r`n" "The change was accepted, but publication failed. Use Force publish to retry, without repeating the change.`r`n`r`n") + $_.Exception.Message)
        try { Read-ZoneRecords } catch { Show-Warning $_.Exception.Message }
        Set-Status (Get-OvhText 'Pubblicazione fallita: riprovare con Forza pubblicazione.' 'Publication failed: retry with Force publish.')
        return
    }
    try { Read-ZoneRecords }
    catch { Set-Status (Get-OvhText 'Zona pubblicata; ricaricamento fallito.' 'Zone published; reload failed.'); Show-Warning ((Get-OvhText "Zona pubblicata, ma lettura record fallita. Usa Ricarica.`r`n" "Zone published, but record loading failed. Use Reload.`r`n") + $_.Exception.Message) }
}

function New-Label($Parent,[string]$Text,[int]$X,[int]$Y,[int]$Width=120) {
    $c = New-Object Windows.Forms.Label
    $c.Text = $Text; $c.SetBounds($X,$Y,$Width,23)
    $Parent.Controls.Add($c); return $c
}
function New-TextBox($Parent,[int]$X,[int]$Y,[int]$Width,[bool]$Secret=$false) {
    $c = New-Object Windows.Forms.TextBox
    $c.SetBounds($X,$Y,$Width,25); $c.UseSystemPasswordChar = $Secret
    $Parent.Controls.Add($c); return $c
}
function New-Button($Parent,[string]$Text,[int]$X,[int]$Y,[int]$Width=120) {
    $c = New-Object Windows.Forms.Button
    $c.Text = $Text; $c.SetBounds($X,$Y,$Width,30)
    $Parent.Controls.Add($c); return $c
}
function New-Combo($Parent,[int]$X,[int]$Y,[int]$Width) {
    $c = New-Object Windows.Forms.ComboBox
    $c.DropDownStyle = 'DropDownList'; $c.SetBounds($X,$Y,$Width,26)
    $Parent.Controls.Add($c); return $c
}

function Show-RecordDialog([string]$Zone, $Record = $null) {
    $editing = $null -ne $Record
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = if ($editing) { Get-OvhText "Modifica record - $Zone" "Edit record - $Zone" } else { Get-OvhText "Nuovo record - $Zone" "New record - $Zone" }
    $dialog.ClientSize = [Drawing.Size]::new(610,330)
    $dialog.StartPosition = 'CenterParent'; $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false; $dialog.MinimizeBox = $false; $dialog.Font = $form.Font
    [void](New-Label $dialog (Get-OvhText 'Tipo' 'Type') 16 19)
    $typeBox = New-Combo $dialog 148 15 440
    if ($editing) {
        [void]$typeBox.Items.Add([string]$Record.fieldType)
        $typeBox.SelectedIndex = 0; $typeBox.Enabled = $false
    } else {
        $typeBox.Items.AddRange([object[]]$script:Types); $typeBox.SelectedIndex = 0
    }
    [void](New-Label $dialog (Get-OvhText 'Sottodominio' 'Subdomain') 16 57)
    $sub = New-TextBox $dialog 148 53 440
    $sub.Text = if ($editing -and $Record.subDomain) { [string]$Record.subDomain } else { '@' }
    [void](New-Label $dialog (Get-OvhText 'Destinazione' 'Target') 16 95)
    $target = New-TextBox $dialog 148 91 440
    if ($editing) { $target.Text = [string]$Record.target }
    [void](New-Label $dialog (Get-OvhText 'TTL (secondi)' 'TTL (seconds)') 16 133)
    $ttlBox = New-Object Windows.Forms.NumericUpDown
    $ttlBox.SetBounds(148,129,160,25); $ttlBox.Minimum = 0; $ttlBox.Maximum = 2147483647; $ttlBox.Value = 300
    if ($editing) { $ttlBox.Value = [decimal]$Record.ttl }
    $dialog.Controls.Add($ttlBox)
    $hint = New-Object Windows.Forms.Label
    $hint.SetBounds(16,169,575,105)
    $hint.Text = (Get-OvhText "@ o vuoto = dominio principale. Usa il nome relativo (es. www).`r`nTTL 0 = TTL predefinito della zona.`r`nA: 203.0.113.10 | AAAA: 2001:db8::1 | CNAME: host.example.net.`r`nMX: 10 mail.example.net. | SRV: 0 5 443 host.example.net.`r`nTXT / DKIM / DMARC / CAA: inserisci il target nel formato DNS OVH." "@ or empty = zone apex. Use a relative name (e.g. www).`r`nTTL 0 = default zone TTL.`r`nA: 203.0.113.10 | AAAA: 2001:db8::1 | CNAME: host.example.net.`r`nMX: 10 mail.example.net. | SRV: 0 5 443 host.example.net.`r`nTXT / DKIM / DMARC / CAA: enter the target in OVH DNS format.")
    $dialog.Controls.Add($hint)
    if ($editing) { $hint.Text += (Get-OvhText "`r`nIl tipo non è modificabile tramite API." "`r`nThe record type cannot be changed through the API.") }
    $buttonText = if ($editing) { Get-OvhText 'Salva' 'Save' } else { Get-OvhText 'Aggiungi' 'Add' }
    $ok = New-Button $dialog $buttonText 354 284 112; $ok.DialogResult = 'OK'
    $cancel = New-Button $dialog (Get-OvhText 'Annulla' 'Cancel') 476 284 112; $cancel.DialogResult = 'Cancel'
    $dialog.AcceptButton = $ok; $dialog.CancelButton = $cancel
    try {
        while ($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK) {
            $kind = [string]$typeBox.SelectedItem
            $name = $sub.Text.Trim()
            $value = $target.Text.Trim()
            # Preserve exact API values for untouched fields (including quoted TXT data).
            if ($editing -and $target.Text -ceq [string]$Record.target) { $value = [string]$Record.target }
            $originalName = if ($editing -and $Record.subDomain) { [string]$Record.subDomain } else { '@' }
            $nameUnchanged = $editing -and ($sub.Text -ceq $originalName)
            if ($nameUnchanged) { $name = [string]$Record.subDomain }
            elseif ($name -eq '@' -or $name.TrimEnd('.') -ieq $Zone) { $name = '' }
            elseif ($name.TrimEnd('.').EndsWith('.' + $Zone,[StringComparison]::OrdinalIgnoreCase)) {
                $name = $name.TrimEnd('.'); $name = $name.Substring(0,$name.Length-$Zone.Length-1)
            }
            $problem = $null
            if ([string]::IsNullOrWhiteSpace($value)) { $problem = (Get-OvhText 'La destinazione non può essere vuota.' 'The target cannot be empty.') }
            elseif (-not $nameUnchanged -and ($name.EndsWith('.') -or $name -match '[\s@/]')) { $problem = (Get-OvhText 'Usa un sottodominio relativo alla zona selezionata.' 'Use a subdomain relative to the selected zone.') }
            elseif ($kind -eq 'A' -or $kind -eq 'AAAA') {
                $ip = $null
                $valid = [Net.IPAddress]::TryParse($value,[ref]$ip)
                if ($kind -eq 'A' -and (-not $valid -or $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork -or $value -notmatch '^\d{1,3}(\.\d{1,3}){3}$')) { $problem = (Get-OvhText 'Indirizzo IPv4 non valido.' 'Invalid IPv4 address.') }
                if ($kind -eq 'AAAA' -and (-not $valid -or $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetworkV6 -or $value.Contains('%'))) { $problem = (Get-OvhText 'Indirizzo IPv6 non valido.' 'Invalid IPv6 address.') }
            }
            if ($problem) { [void][Windows.Forms.MessageBox]::Show($form,$problem,(Get-OvhText 'Record non valido' 'Invalid record'),'OK','Warning'); continue }
            if ($editing) {
                $changes = @{}
                if ($name -cne [string]$Record.subDomain) { $changes.subDomain = $name }
                if ($value -cne [string]$Record.target) { $changes.target = $value }
                if ([int]$ttlBox.Value -ne [int]$Record.ttl) { $changes.ttl = [int]$ttlBox.Value }
                return $changes
            }
            return @{ fieldType = $kind; subDomain = $name; target = $value; ttl = [int]$ttlBox.Value }
        }
        return $null
    } finally { $dialog.Dispose() }
}

function Get-SelectedProfile {
    if ($profileBox.SelectedIndex -ge 0 -and $profileBox.SelectedIndex -lt $script:ProfileList.Count) {
        return $script:ProfileList[$profileBox.SelectedIndex]
    }
}
function Reset-Connection {
    $script:Credentials = $null
    $script:Api = $null
    $script:ClockOffset = 0L
    $script:ActiveProfile = $null
    $script:LoadedZone = $null
    $script:Records = @()
    $zoneBox.Items.Clear()
    $grid.Rows.Clear()
    $search.Clear()
    $form.Text = 'OVH DNS Manager'
    Set-Status (Get-OvhText 'Non connesso. Seleziona un profilo e premi Connetti.' 'Disconnected. Select a profile and click Connect.')
}
function Refresh-Profiles([string]$SelectId) {
    $script:ProfileList = @([Leproide.OvhVault]::List() | Sort-Object Name,Id)
    $script:DefaultId = [Leproide.OvhVault]::GetDefault()
    $profileBox.Items.Clear()
    $selectedIndex = -1
    for ($i=0; $i -lt $script:ProfileList.Count; $i++) {
        $p = $script:ProfileList[$i]
        $caption = $p.Name
        if ($p.Id -eq $script:DefaultId) { $caption += (Get-OvhText ' [predefinito]' ' [default]') }
        [void]$profileBox.Items.Add($caption)
        if ($p.Id -eq $SelectId) { $selectedIndex = $i }
    }
    $profileBox.SelectedIndex = $selectedIndex
}
function Get-ProfileData([string]$Id) {
    $json = [Leproide.OvhVault]::Load($Id)
    if (-not $json) { throw (Get-OvhText 'Profilo non trovato nel Credential Manager.' 'Profile not found in Credential Manager.') }
    $data = ConvertFrom-Json -InputObject $json
    return @{ AK=[string]$data.AK; AS=[string]$data.AS; CK=[string]$data.CK; Region=[string]$data.Region }
}
function Open-OvhSession([hashtable]$Data) {
    Reset-Connection
    if (-not $Data.Region -or -not $script:Endpoints.ContainsKey($Data.Region) -or -not $Data.AK -or -not $Data.AS -or -not $Data.CK) {
        throw (Get-OvhText 'Endpoint o credenziali non validi.' 'Invalid endpoint or credentials.')
    }
    $script:Api = $script:Endpoints[$Data.Region]
    $script:Credentials = @{ AK=$Data.AK; AS=$Data.AS; CK=$Data.CK }
    try {
        Set-Status (Get-OvhText 'Verifica credenziali OVHcloud ...' 'Verifying OVHcloud credentials ...')
        $remoteTime = Invoke-RestMethod -Uri "$script:Api/auth/time" -Method Get -TimeoutSec 30 -MaximumRedirection 0 -ErrorAction Stop
        $script:ClockOffset = [long]$remoteTime - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $zones = @(Invoke-Ovh GET '/domain/zone' | ForEach-Object {
            foreach ($z in $_) { if ($z -is [string] -and $z -and $z -notmatch '[\s/]') { $z } }
        } | Sort-Object -Unique)
        return $zones
    } catch { Reset-Connection; throw }
}
function Activate-OvhSession([string]$Name,[string]$Id,[string[]]$Zones) {
    $script:ActiveProfile = $Id
    $form.Text = "OVH DNS Manager - $Name"
    foreach ($z in $Zones) { [void]$zoneBox.Items.Add($z) }
    if ($zoneBox.Items.Count -eq 0) { Set-Status (Get-OvhText 'Connesso: nessuna zona DNS accessibile.' 'Connected: no accessible DNS zones.'); return }
    $zoneBox.SelectedIndex = 0
    Read-ZoneRecords
}
function Connect-SavedProfile($SavedProfile) {
    Reset-Connection
    $data = Get-ProfileData $SavedProfile.Id
    $zones = @(Open-OvhSession $data)
    Activate-OvhSession $SavedProfile.Name $SavedProfile.Id $zones
}
function Show-ProfileDialog($SavedProfile,[bool]$Temporary) {
    $data = @{ AK=''; AS=''; CK=''; Region='EU' }
    if ($SavedProfile) { $data = Get-ProfileData $SavedProfile.Id }
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = if ($Temporary) { Get-OvhText 'Connessione temporanea' 'Temporary connection' } elseif ($SavedProfile) { Get-OvhText 'Modifica profilo' 'Edit profile' } else { Get-OvhText 'Nuovo profilo' 'New profile' }
    $dialog.ClientSize = [Drawing.Size]::new(570,330)
    $dialog.FormBorderStyle = 'FixedDialog'; $dialog.StartPosition = 'CenterParent'; $dialog.MaximizeBox = $false; $dialog.MinimizeBox = $false; $dialog.Font = $form.Font
    [void](New-Label $dialog (Get-OvhText 'Nome profilo' 'Profile name') 12 12 150)
    $nameBox = New-TextBox $dialog 170 10 385
    $nameBox.MaxLength = 100
    if ($SavedProfile) { $nameBox.Text = $SavedProfile.Name }
    if ($Temporary) { $nameBox.Text = (Get-OvhText 'Temporaneo' 'Temporary'); $nameBox.Enabled = $false }
    [void](New-Label $dialog 'Endpoint' 12 52 150)
    $region = New-Combo $dialog 170 50 385
    [void]$region.Items.AddRange([object[]]@('EU','CA','US'))
    $region.SelectedItem = $data.Region
    if ($region.SelectedIndex -lt 0) { $region.SelectedIndex = 0 }
    [void](New-Label $dialog 'Application Key' 12 92 150)
    [void](New-Label $dialog 'Application Secret' 12 132 150)
    [void](New-Label $dialog 'Consumer Key' 12 172 150)
    $keyBox = New-TextBox $dialog 170 90 385 $true
    $secretBox = New-TextBox $dialog 170 130 385 $true
    $consumerBox = New-TextBox $dialog 170 170 385 $true
    $keyBox.Text=$data.AK; $secretBox.Text=$data.AS; $consumerBox.Text=$data.CK
    $link = New-Object Windows.Forms.LinkLabel
    $link.Text = Get-OvhText 'Genera credenziali API per questo endpoint' 'Create API credentials for this endpoint'
    $link.SetBounds(12,210,540,23); $dialog.Controls.Add($link)
    # Capture the local ComboBox explicitly for the WinForms event handler.
    $link.Tag = $region
    $link.Add_LinkClicked({
        param($sender,$eventArgs)
        $base = switch ([string]$sender.Tag.SelectedItem) { 'CA' {'https://ca.api.ovh.com'} 'US' {'https://api.us.ovhcloud.com'} default {'https://eu.api.ovh.com'} }
        Start-Process "$base/createToken/"
    })
    $hint = Get-OvhText 'Le credenziali verranno verificate prima di proseguire.' 'Credentials will be verified before proceeding.'
    [void](New-Label $dialog $hint 12 240 545)
    $ok = New-Button $dialog (Get-OvhText 'Connetti' 'Connect') 280 282 135
    if (-not $Temporary) { $ok.Text = Get-OvhText 'Salva e connetti' 'Save and connect' }
    $cancel = New-Button $dialog (Get-OvhText 'Annulla' 'Cancel') 425 282 130
    $ok.DialogResult = 'OK'; $cancel.DialogResult = 'Cancel'; $dialog.AcceptButton=$ok; $dialog.CancelButton=$cancel
    try {
        while ($dialog.ShowDialog($form) -eq 'OK') {
            $name = $nameBox.Text.Trim()
            $problem = $null
            if (-not $name -or $name -match '[\x00-\x1f]') { $problem = Get-OvhText 'Nome profilo non valido.' 'Invalid profile name.' }
            elseif (-not $Temporary -and @($script:ProfileList | Where-Object { $_.Name -ieq $name -and (-not $SavedProfile -or $_.Id -ne $SavedProfile.Id) }).Count -gt 0) { $problem = Get-OvhText 'Esiste già un profilo con questo nome.' 'A profile with this name already exists.' }
            elseif (-not $keyBox.Text.Trim() -or -not $secretBox.Text.Trim() -or -not $consumerBox.Text.Trim()) { $problem = Get-OvhText 'Inserisci AK, AS e CK.' 'Enter AK, AS and CK.' }
            if ($problem) { [void][Windows.Forms.MessageBox]::Show($dialog,$problem,'OVH DNS Manager','OK','Warning'); continue }
            return @{ Name=$name; AK=$keyBox.Text.Trim(); AS=$secretBox.Text.Trim(); CK=$consumerBox.Text.Trim(); Region=[string]$region.SelectedItem }
        }
        return $null
    } finally { $keyBox.Clear(); $secretBox.Clear(); $consumerBox.Clear(); $dialog.Dispose() }
}
function Start-ProfileDialog($SavedProfile,[bool]$Temporary) {
    $data = Show-ProfileDialog $SavedProfile $Temporary
    if ($null -eq $data) { return }
    # Never leave previous account zones visible while authenticating a new account.
    $zones = @(Open-OvhSession $data)
    if ($Temporary) {
        $profileBox.SelectedIndex = -1
        Activate-OvhSession $data.Name 'temporary' $zones
        return
    }
    $id = if ($SavedProfile) { $SavedProfile.Id } else { [Guid]::NewGuid().ToString('N') }
    try {
        $json = ConvertTo-Json -InputObject @{ AK=$data.AK; AS=$data.AS; CK=$data.CK; Region=$data.Region } -Compress
        [Leproide.OvhVault]::Save($id,$data.Name,$json)
        Refresh-Profiles $id
    } catch { Reset-Connection; throw }
    Activate-OvhSession $data.Name $id $zones
}

$form = New-Object Windows.Forms.Form
$form.Text = 'OVH DNS Manager'
$form.ClientSize = [Drawing.Size]::new(1120,650)
$form.MinimumSize = [Drawing.Size]::new(1140,690)
$form.StartPosition = 'CenterScreen'
$form.Font = [Drawing.Font]::new('Segoe UI',10)
$form.AutoScaleMode = 'Dpi'

[void](New-Label $form (Get-OvhText 'Profilo OVH' 'OVH profile') 12 13 175)
$profileBox = New-Combo $form 12 38 220
$connect = New-Button $form (Get-OvhText 'Connetti' 'Connect') 240 34 100
$disconnect = New-Button $form (Get-OvhText 'Disconnetti' 'Disconnect') 346 34 104
$newProfile = New-Button $form (Get-OvhText 'Nuovo' 'New') 456 34 90
$editProfile = New-Button $form (Get-OvhText 'Modifica' 'Edit') 552 34 90
$deleteProfile = New-Button $form (Get-OvhText 'Elimina' 'Delete') 648 34 90
$defaultProfile = New-Button $form (Get-OvhText 'Predefinito' 'Set default') 744 34 130
$temporaryProfile = New-Button $form (Get-OvhText 'Temporaneo' 'Temporary') 880 34 145

[void](New-Label $form (Get-OvhText 'Zona DNS' 'DNS zone') 12 86 100)
$zoneBox = New-Combo $form 110 81 235
$reload = New-Button $form (Get-OvhText 'Ricarica' 'Reload') 355 78 95
$add = New-Button $form (Get-OvhText 'Aggiungi record' 'Add record') 460 78 137
$editRecord = New-Button $form (Get-OvhText 'Modifica record' 'Edit record') 607 78 137
$delete = New-Button $form (Get-OvhText 'Elimina record' 'Delete record') 754 78 137
$publish = New-Button $form (Get-OvhText 'Forza pubblicazione' 'Force publish') 901 78 180
$backupZone = New-Button $form (Get-OvhText 'Backup zona' 'Backup zone') 12 119 150
$backupAll = New-Button $form (Get-OvhText 'Backup tutte le zone' 'Backup all zones') 174 119 192
$restoreZone = New-Button $form (Get-OvhText 'Ripristina zona' 'Restore zone') 378 119 150
[void](New-Label $form (Get-OvhText 'Cerca:' 'Search:') 540 127 68)
$search = New-TextBox $form 610 122 498
$search.Anchor = 'Top, Left, Right'

$grid = New-Object Windows.Forms.DataGridView
$grid.SetBounds(12,158,1096,455)
$grid.Anchor = 'Top, Bottom, Left, Right'
$grid.AllowUserToAddRows = $false; $grid.AllowUserToDeleteRows = $false
$grid.ReadOnly = $true; $grid.MultiSelect = $false; $grid.SelectionMode = 'FullRowSelect'
$grid.RowHeadersVisible = $false; $grid.BackgroundColor = [Drawing.SystemColors]::Window
$grid.AutoSizeRowsMode = 'None'; $grid.ClipboardCopyMode = 'EnableWithoutHeaderText'
$grid.AlternatingRowsDefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(242,246,250)
foreach ($column in @(@('ID','ID',90),@('Host',(Get-OvhText 'Sottodominio' 'Subdomain'),235),@('Type',(Get-OvhText 'Tipo' 'Type'),85),@('Target',(Get-OvhText 'Destinazione' 'Target'),510),@('TTL','TTL',90))) {
    $c = New-Object Windows.Forms.DataGridViewTextBoxColumn
    $c.Name = $column[0]; $c.HeaderText = $column[1]; $c.Width = $column[2]; $c.SortMode = 'Automatic'
    if ($c.Name -eq 'ID') { $c.ValueType = [long] }
    if ($c.Name -eq 'TTL') { $c.ValueType = [int] }
    if ($c.Name -eq 'Target') { $c.AutoSizeMode = 'Fill'; $c.MinimumWidth = 150 }
    [void]$grid.Columns.Add($c)
}
$form.Controls.Add($grid)
$status = New-Label $form (Get-OvhText 'Crea o seleziona un profilo OVH.' 'Create or select an OVH profile.') 12 623 1096
$status.Anchor = 'Bottom, Left, Right'

$profileBox.Add_SelectedIndexChanged({
    if (-not $script:Busy) { Invoke-Busy { Reset-Connection } }
})
$connect.Add_Click({ Invoke-Busy { $p = Get-SelectedProfile; if ($p) { Connect-SavedProfile $p } } })
$disconnect.Add_Click({ Invoke-Busy { Reset-Connection } })
$newProfile.Add_Click({ Invoke-Busy { Start-ProfileDialog $null $false } })
$temporaryProfile.Add_Click({ Invoke-Busy { Start-ProfileDialog $null $true } })
$editProfile.Add_Click({ Invoke-Busy { $p = Get-SelectedProfile; if ($p) { Start-ProfileDialog $p $false } } })
$deleteProfile.Add_Click({
    $p = Get-SelectedProfile
    if (-not $p) { return }
    $answer = [Windows.Forms.MessageBox]::Show($form,(Get-OvhText "Eliminare il profilo '$($p.Name)' dal Credential Manager? Il token OVH non verrà revocato." "Delete profile '$($p.Name)' from Credential Manager? The OVH token will not be revoked."),'OVH DNS Manager','YesNo','Warning','Button2')
    if ($answer -ne 'Yes') { return }
    Invoke-Busy {
        Reset-Connection
        [Leproide.OvhVault]::Delete($p.Id)
        if ($p.Id -eq $script:DefaultId) { [Leproide.OvhVault]::SetDefault($null) }
        Refresh-Profiles ''
    }
})
$defaultProfile.Add_Click({ Invoke-Busy {
    $p = Get-SelectedProfile
    if (-not $p) { return }
    if ($p.Id -eq $script:DefaultId) { [Leproide.OvhVault]::SetDefault($null) }
    else { [Leproide.OvhVault]::SetDefault($p.Id) }
    Refresh-Profiles $p.Id
} })
$zoneBox.Add_SelectedIndexChanged({ if (-not $script:Busy) { Invoke-Busy { Read-ZoneRecords } } })
$reload.Add_Click({ Invoke-Busy { Read-ZoneRecords } })
$backupZone.Add_Click({ Start-ZoneBackup -Zones @((Get-SelectedZone)) })
$restoreZone.Add_Click({ Start-ZoneRestore -Zone (Get-SelectedZone) })
$backupAll.Add_Click({
    $allZones = @(foreach ($item in $zoneBox.Items) { [string]$item })
    Start-ZoneBackup -Zones $allZones
})
$search.Add_TextChanged({ if (-not $script:Busy -and $script:LoadedZone) { Update-Grid } })
$grid.Add_SelectionChanged({ Update-Controls })
$add.Add_Click({
    $zone = Get-SelectedZone
    $body = Show-RecordDialog $zone
    if ($null -eq $body) { return }
    Invoke-Busy {
        Set-Status (Get-OvhText "Creazione record in $zone ..." "Creating record in $zone ...")
        $path = Get-ZonePath $zone
        [void](Invoke-Ovh POST "$path/record" -Body $body)
        Publish-And-Reload $zone
    }
})
function Start-RecordEdit {
    if ($script:Busy -or -not $editRecord.Enabled -or $grid.SelectedRows.Count -ne 1) { return }
    $zone = Get-SelectedZone
    $record = $grid.SelectedRows[0].Tag
    if ($null -eq $record -or $script:LoadedZone -ne $zone) { return }
    $body = Show-RecordDialog $zone $record
    if ($null -eq $body -or $body.Count -eq 0) { return }
    $id = [long]$record.id
    Invoke-Busy {
        $path = Get-ZonePath $zone
        # Detect changes made elsewhere since the row was loaded before overwriting it.
        $current = Invoke-Ovh GET "$path/record/$id"
        if ($null -eq $current -or [string]$current.fieldType -cne [string]$record.fieldType -or
            [string]$current.subDomain -cne [string]$record.subDomain -or
            [string]$current.target -cne [string]$record.target -or [int]$current.ttl -ne [int]$record.ttl) {
            Read-ZoneRecords
            throw (Get-OvhText 'Il record è cambiato sul server. Controlla i valori aggiornati e riprova.' 'The record changed on the server. Review the refreshed values and try again.')
        }
        Set-Status (Get-OvhText "Modifica record $id ..." "Updating record $id ...")
        [void](Invoke-Ovh PUT "$path/record/$id" -Body $body)
        Publish-And-Reload $zone
    }
}
$editRecord.Add_Click({ Start-RecordEdit })
$grid.Add_CellDoubleClick({
    param($sender,$eventArgs)
    if ($eventArgs.RowIndex -ge 0 -and $editRecord.Enabled -and $grid.SelectedRows.Count -eq 1 -and $grid.SelectedRows[0].Index -eq $eventArgs.RowIndex) {
        Start-RecordEdit
    }
})
$delete.Add_Click({
    if ($grid.SelectedRows.Count -ne 1) { return }
    $record = $grid.SelectedRows[0].Tag
    if ($null -eq $record) { return }
    $zone = Get-SelectedZone
    $hostName = if ($record.subDomain) { "$($record.subDomain).$zone" } else { $zone }
    $message = (Get-OvhText "Eliminare definitivamente questo record?`r`n`r`nZona: $zone`r`nID: $($record.id)`r`nNome: $hostName`r`nTipo: $($record.fieldType)`r`nDestinazione: $($record.target)`r`nTTL: $($record.ttl)" "Permanently delete this record?`r`n`r`nZone: $zone`r`nID: $($record.id)`r`nName: $hostName`r`nType: $($record.fieldType)`r`nTarget: $($record.target)`r`nTTL: $($record.ttl)")
    $answer = [Windows.Forms.MessageBox]::Show($form,$message,(Get-OvhText 'Conferma eliminazione' 'Confirm deletion'),'YesNo','Warning','Button2')
    if ($answer -ne [Windows.Forms.DialogResult]::Yes) { return }
    Invoke-Busy {
        Set-Status (Get-OvhText "Eliminazione record $($record.id) ..." "Deleting record $($record.id) ...")
        $path = Get-ZonePath $zone
        [void](Invoke-Ovh DELETE "$path/record/$($record.id)")
        Publish-And-Reload $zone
    }
})
$publish.Add_Click({
    $zone = Get-SelectedZone
    $answer = [Windows.Forms.MessageBox]::Show($form,(Get-OvhText "Pubblicare tutte le modifiche pendenti della zona $zone ?" "Publish all pending changes for zone $zone ?"),(Get-OvhText 'Forza pubblicazione' 'Force publish'),'YesNo','Question','Button2')
    if ($answer -ne [Windows.Forms.DialogResult]::Yes) { return }
    Invoke-Busy {
        $path = Get-ZonePath $zone
        [void](Invoke-Ovh POST "$path/refresh")
        try { Read-ZoneRecords } catch { Set-Status (Get-OvhText 'Zona pubblicata; ricaricamento fallito.' 'Zone published; reload failed.'); Show-Warning ((Get-OvhText "Zona pubblicata. Usa Ricarica.`r`n" "Zone published. Use Reload.`r`n") + $_.Exception.Message) }
    }
})
$form.Add_FormClosed({ $script:Credentials = $null; $script:Api = $null })
$form.Add_Shown({
    Invoke-Busy {
        $default = [Leproide.OvhVault]::GetDefault()
        Refresh-Profiles $default
        $p = Get-SelectedProfile
        if ($p -and $p.Id -eq $default) { Connect-SavedProfile $p }
    }
})
Update-Controls
try { [void]$form.ShowDialog() } finally { $script:Credentials = $null; $script:Api = $null; $form.Dispose() }
