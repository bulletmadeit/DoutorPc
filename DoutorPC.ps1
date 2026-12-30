# Doutor PC 🇵🇹 - PowerShell 5.1 - Licença MIT
# Inspirado na transparência do WinUtil (Chris Titus Tech)
param([switch]$DryRun)

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin -and -not $DryRun) {
    if ($PSCommandPath) { Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" }
    else { Write-Warning 'Abra o menu Iniciar, escreva PowerShell, escolha "Executar como administrador" e repita o comando.' }
    return
}
Add-Type -AssemblyName PresentationFramework

$script:Dir = Join-Path $env:ProgramData 'DoutorPC'
$script:State = Join-Path $script:Dir 'estado.json'
$script:Log = @()
$logBase = if ($PSScriptRoot) { $PSScriptRoot } else { [Environment]::GetFolderPath('Desktop') }

function Add-Log($t) { $script:Log += "$(Get-Date -Format 'HH:mm:ss')  $t" }
function Invoke-Step($Nome, [scriptblock]$Acao) {
    if ($DryRun) { Add-Log "[SIMULAÇÃO] $Nome"; return }
    try { & $Acao; Add-Log "OK: $Nome" } catch { Add-Log "FALHOU: $Nome - $($_.Exception.Message)" }
}

function Get-SystemProfile {
    $v = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $chassis = (Get-CimInstance Win32_SystemEnclosure).ChassisTypes
    $tipo = 'Desktop'
    if ((Get-CimInstance Win32_Battery) -or ($chassis | Where-Object { $_ -in 8,9,10,11,14,30,31,32 })) { $tipo = 'Portátil' }
    if ("$($cs.Manufacturer) $($cs.Model)" -match 'Virtual|VMware|KVM|QEMU') { $tipo = 'Máquina virtual' }
    $disco = 'Desconhecido'
    try {
        $d = Get-Partition -DriveLetter $env:SystemDrive[0] -ErrorAction Stop | Get-Disk
        $p = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq "$($d.Number)" }
        if ($d.BusType -eq 'NVMe') { $disco = 'NVMe' } elseif ("$($p.MediaType)" -in 'HDD','SSD') { $disco = "$($p.MediaType)" }
    } catch { Add-Log 'Tipo de disco não identificado.' }
    $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    [pscustomobject]@{
        Windows = "Windows $(if ([int]$v.CurrentBuildNumber -ge 22000) {11} else {10}) $($v.EditionID) $($v.DisplayVersion) (build $($v.CurrentBuildNumber).$($v.UBR))"
        Tipo = $tipo; Disco = $disco
        CPU = "$($cpu.Name.Trim()) ($($cpu.NumberOfCores) núcleos)"
        RamGB = [math]::Round($cs.TotalPhysicalMemory/1GB,1)
        RamLivreMB = [int]($os.FreePhysicalMemory/1KB)
        DiscoGB = [math]::Round($c.Size/1GB,1)
        LivreGB = [math]::Round($c.FreeSpace/1GB,2)
        Energia = "$(powercfg /getactivescheme)" -replace '^.*?:\s*',''
        Servicos = (@('SysMain','WSearch','DiagTrack') | ForEach-Object {
            $s = Get-Service $_ -ErrorAction SilentlyContinue
            if ($s) { "$_=$($s.StartType)/$($s.Status)" } }) -join ', '
    }
}

function New-SafeRestorePoint {
    if ($DryRun) { Add-Log '[SIMULAÇÃO] Ponto de restauro'; return $true }
    for ($i = 0; $i -lt 2; $i++) {
        try {
            Checkpoint-Computer -Description 'DoutorPC' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningVariable w -WarningAction SilentlyContinue
            if ($w) { return ([Windows.MessageBox]::Show("O Windows não criou um ponto novo (já existe um das últimas 24 horas). Alterações feitas depois desse ponto perdem-se se o usar. Continuar?",'Ponto de restauro','YesNo') -eq 'Yes') }
            Add-Log 'Ponto de restauro criado.'; return $true
        } catch {
            if ($i -or [Windows.MessageBox]::Show('Não foi possível criar o ponto de restauro. Ativar a Proteção do Sistema e tentar de novo?','Ponto de restauro','YesNo') -ne 'Yes') { break }
            try { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop } catch { break }
        }
    }
    Add-Log 'Sem ponto de restauro: nada foi alterado.'; return $false
}

# Guarda o valor original uma única vez, para o poder repor
function Get-State {
    $h = @{}
    if (Test-Path $script:State) { (Get-Content $script:State -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } }
    $h
}
function Save-Original($Key, $Data) {
    $h = Get-State
    if (-not $h.ContainsKey($Key)) {
        $h[$Key] = $Data
        New-Item $script:Dir -ItemType Directory -Force -ErrorAction Stop | Out-Null
        $h | ConvertTo-Json -Depth 4 | Set-Content $script:State -Encoding UTF8 -ErrorAction Stop
    }
}
function Set-Svc($Name, $Mode) {
    if (-not (Get-Service $Name -ErrorAction SilentlyContinue)) { return }
    Invoke-Step "Serviço $Name -> $Mode" {
        $k = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
        $r = Get-ItemProperty $k
        Save-Original "S|$Name" @{ Start = $r.Start; Delayed = [int]$r.DelayedAutostart; Running = ((Get-Service $Name).Status -eq 'Running') }
        Set-Service $Name -StartupType $Mode -ErrorAction Stop
        if ($Mode -eq 'Disabled') { Stop-Service $Name -Force -ErrorAction SilentlyContinue }
    }
}
function Set-Reg($Path, $Name, $Value, $Type = 'DWord') {
    Invoke-Step "Registo $Name = $Value" {
        $old = (Get-ItemProperty $Path -ErrorAction SilentlyContinue).$Name
        Save-Original "R|$Path|$Name" @{ Value = $old; Type = $Type }
        if (-not (Test-Path $Path)) { New-Item $Path -Force | Out-Null }
        New-ItemProperty $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
    }
}

# Só apaga ficheiros temporários com mais de 2 dias e nunca segue atalhos de pasta
function Remove-OldTemp($Folder) {
    foreach ($i in Get-ChildItem -LiteralPath $Folder -Force -ErrorAction SilentlyContinue) {
        if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($i.PSIsContainer) { Remove-OldTemp $i.FullName }
        elseif ($i.LastWriteTime -lt (Get-Date).AddDays(-2)) {
            $n = $i.Length
            if (-not $DryRun) { try { Remove-Item -LiteralPath $i.FullName -Force -ErrorAction Stop } catch { continue } }
            $script:Freed += $n
        }
    }
}
function Invoke-Cleanup {
    $script:Freed = 0
    Remove-OldTemp "$env:LOCALAPPDATA\Temp"
    Remove-OldTemp "$env:SystemRoot\Temp"
    Add-Log ("Temporários {0}: {1:N0} MB" -f $(if ($DryRun) {'que seriam apagados'} else {'apagados'}), ($script:Freed/1MB))
}

function Set-Privacy {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0
    Set-Svc 'DiagTrack' 'Disabled'
}
function Set-ProfileLegacyHDD {
    Set-Privacy
    Set-Svc 'SysMain' 'Disabled'; Set-Svc 'WSearch' 'Disabled'; Set-Svc 'MapsBroker' 'Manual'
    $p = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
    Set-Reg $p 'PublishUserActivities' 0; Set-Reg $p 'UploadUserActivities' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors' 'DisableLocation' 1
    Set-Reg 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
    Invoke-Cleanup
}
function Set-ProfileBalanced { Set-Privacy; Invoke-Cleanup }
function Set-ProfilePerformance {
    Set-ProfileBalanced
    $g = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    if ($script:PC.Tipo -eq 'Desktop' -and "$(powercfg /list)" -match $g) {
        Invoke-Step 'Plano de Alto Desempenho' {
            $old = [regex]::Match("$(powercfg /getactivescheme)", '[0-9a-f-]{36}').Value
            Save-Original 'P|plano' @{ Guid = $old }
            powercfg /setactive $g
        }
    } else { Add-Log 'Plano de energia mantido (portátil, VM ou plano indisponível).' }
}

function Invoke-Rollback {
    $h = Get-State
    if (-not $h.Count) { Add-Log 'Não há alterações guardadas.'; return }
    $before = $script:Log.Count
    foreach ($key in $h.Keys) {
        $t = $key.Split('|'); $d = $h[$key]
        Invoke-Step "Repor $($t[-1])" {
            if ($t[0] -eq 'S') {
                $m = @{2='auto';3='demand';4='disabled'}[[int]$d.Start]
                if ($d.Delayed -and $d.Start -eq 2) { $m = 'delayed-auto' }
                sc.exe config $t[1] start= $m | Out-Null
                if ($LASTEXITCODE) { throw 'sc.exe falhou' }
                if ($d.Running) { Start-Service $t[1] -ErrorAction Stop }
            } elseif ($t[0] -eq 'R') {
                if ($null -eq $d.Value) { Remove-ItemProperty $t[1] -Name $t[2] -ErrorAction SilentlyContinue }
                else { New-ItemProperty $t[1] -Name $t[2] -Value $d.Value -PropertyType $d.Type -Force -ErrorAction Stop | Out-Null }
            } else { powercfg /setactive $d.Guid }
        }
    }
    if (-not $DryRun -and -not ($script:Log | Select-Object -Skip $before | Select-String 'FALHOU')) { Remove-Item $script:State }
}

function Show-Summary($A, $B) {
    "ANTES -> DEPOIS`nRAM livre: $($A.RamLivreMB) MB -> $($B.RamLivreMB) MB`nEspaço livre: $($A.LivreGB) GB -> $($B.LivreGB) GB`nEnergia: $($A.Energia) -> $($B.Energia)`nServiços antes: $($A.Servicos)`nServiços depois: $($B.Servicos)`n`nReinicie o PC. Grandes atualizações do Windows podem repor definições."
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
 Title="Doutor PC (PT)" Width="820" Height="680" MinWidth="700" MinHeight="500" Background="#0B1220" Foreground="#E8F1FF" FontFamily="Segoe UI" WindowStartupLocation="CenterScreen">
 <Window.Resources>
  <Style TargetType="Button">
   <Setter Property="Foreground" Value="#04121C"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Margin" Value="5"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Border x:Name="b" CornerRadius="12" Padding="14,12" BorderThickness="2" BorderBrush="Transparent">
     <Border.Background><LinearGradientBrush EndPoint="1,1"><GradientStop Color="#4CC9F0"/><GradientStop Color="#34D399" Offset="1"/></LinearGradientBrush></Border.Background>
     <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
    </Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="White"/></Trigger></ControlTemplate.Triggers>
   </ControlTemplate></Setter.Value></Setter>
  </Style>
 </Window.Resources>
 <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20">
  <TextBlock FontSize="28" FontWeight="Bold" Text="&#x1F6E1; Doutor PC · Portugal"/>
  <TextBlock Foreground="#6EE7B7" Margin="0,4,0,12" TextWrapping="Wrap" Text="&#x2714; Não apaga fotos, vídeos, documentos nem pastas pessoais"/>
  <Border Background="#162238" CornerRadius="14" Padding="16"><StackPanel>
   <TextBlock FontWeight="Bold" FontSize="17" Text="Deteção Inteligente de Hardware"/>
   <TextBlock x:Name="Info" Margin="0,8" TextWrapping="Wrap"/>
   <TextBlock x:Name="RamT"/><ProgressBar x:Name="Ram" Height="10" Margin="0,4,0,8" Foreground="#4CC9F0"/>
   <TextBlock x:Name="DiskT"/><ProgressBar x:Name="Disk" Height="10" Margin="0,4,0,8" Foreground="#34D399"/>
   <TextBlock x:Name="Rec" FontWeight="Bold" Foreground="#FBBF24"/>
  </StackPanel></Border>
  <UniformGrid Columns="2" Margin="0,10">
   <Button x:Name="Legacy" Content="Portátil antigo / HDD"/><Button x:Name="Daily" Content="Uso diário / equilibrado"/>
   <Button x:Name="Game" Content="Jogos / desempenho"/><Button x:Name="Clean" Content="Só limpar temporários"/>
   <Button x:Name="Undo" Content="Desfazer alterações"/><Button x:Name="Restore" Content="Abrir Restauro do Sistema"/>
  </UniformGrid>
  <Button x:Name="WinUtil" Content="WinUtil oficial (utilizadores avançados)"/>
  <Border Background="#162238" CornerRadius="14" Padding="16" Margin="0,8"><TextBlock x:Name="Out" TextWrapping="Wrap" Text="Escolha um perfil. Antes de alterar definições é criado um ponto de restauro."/></Border>
 </StackPanel></ScrollViewer>
</Window>
'@
$w = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
function UI($n) { $w.FindName($n) }

function Update-View {
    $p = $script:PC = Get-SystemProfile
    (UI Info).Text = "$($p.Windows)`n$($p.Tipo) | $($p.CPU)`nDisco do sistema: $($p.Disco)"
    (UI RamT).Text = "RAM: $($p.RamGB) GB ($($p.RamLivreMB) MB livres)"
    (UI Ram).Value = 100 - ($p.RamLivreMB / ($p.RamGB*1024) * 100)
    (UI DiskT).Text = "$env:SystemDrive $($p.LivreGB) GB livres de $($p.DiscoGB) GB"
    (UI Disk).Value = 100 - ($p.LivreGB / $p.DiscoGB * 100)
    $r = if ($p.Disco -eq 'HDD' -or $p.RamGB -le 4.2) { 'Portátil antigo / HDD' } else { 'Uso diário / equilibrado' }
    (UI Rec).Text = "Recomendado: $r"
}

function Start-Action($Nome, [scriptblock]$Acao, [bool]$Restore) {
    $msg = "Aplicar: $Nome?"
    if ($Nome -eq 'Portátil antigo / HDD') {
        $msg += "`nDesativa a indexação (a pesquisa fica mais lenta), o SysMain e a localização."
        if ($script:PC.Disco -in 'SSD','NVMe') { $msg += "`nAtenção: este PC tem SSD; o perfil equilibrado é preferível." }
    }
    if ([Windows.MessageBox]::Show($msg,'Confirmar','YesNo') -ne 'Yes') { return }
    $script:Log = @(); $w.Cursor = 'Wait'
    $antes = Get-SystemProfile
    if (-not $Restore -or (New-SafeRestorePoint)) { & $Acao }
    Update-View
    (UI Out).Text = (Show-Summary $antes $script:PC) + "`n`n" + ($script:Log -join "`n")
    try { @("=== $(Get-Date) ===", ($antes | Out-String)) + $script:Log | Add-Content (Join-Path $logBase 'doutorpc_log.txt') -Encoding UTF8 } catch {}
    $w.Cursor = 'Arrow'
}

(UI Legacy).Add_Click({ Start-Action 'Portátil antigo / HDD' { Set-ProfileLegacyHDD } $true })
(UI Daily).Add_Click({ Start-Action 'Uso diário' { Set-ProfileBalanced } $true })
(UI Game).Add_Click({ Start-Action 'Jogos / desempenho' { Set-ProfilePerformance } $true })
(UI Clean).Add_Click({ Start-Action 'Limpar temporários' { Invoke-Cleanup } $false })
(UI Undo).Add_Click({ Start-Action 'Desfazer alterações' { Invoke-Rollback } $false })
(UI Restore).Add_Click({ Start-Process rstrui.exe })
(UI WinUtil).Add_Click({ Start-Process 'https://github.com/ChrisTitusTech/winutil' })
if ($DryRun) { $w.Title += ' (SIMULAÇÃO)' }
Update-View
$w.ShowDialog() | Out-Null
