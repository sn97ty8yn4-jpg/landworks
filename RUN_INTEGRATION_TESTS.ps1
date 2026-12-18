param([string]$Godot = (Join-Path $PSScriptRoot 'runtime/Godot_v4.6.3-stable_win64.exe'))
$ErrorActionPreference = 'Stop'
if (!(Test-Path -LiteralPath $Godot)) { throw 'Specify -Godot with a Godot 4.6.3 executable.' }
$outputDirectory = Join-Path $PSScriptRoot 'validation/integration'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
Set-Content -LiteralPath (Join-Path $PSScriptRoot 'validation/.gdignore') -Value ''
$cases = [ordered]@{
    build_stamp_smoke = 'BUILD_STAMP PASS'
    detailed_skin_smoke = 'DETAILED_SKIN PASS'
    detailed_cab_smoke = 'DETAILED_CAB PASS'
    rigged_model_smoke = 'RIGGED_MODEL PASS'
    coupling_smoke = 'COUPLING PASS'
    reset_smoke = 'RESET PASS'
    machine_feel_smoke = 'MACHINE_FEEL PASS'
    machine_controls_smoke = 'MACHINE_CONTROLS PASS'
    pad_mapping_smoke = 'PAD_MAPPING PASS'
    material_mechanics_smoke = 'MATERIAL_MECHANICS PASS'
    slope_stability_smoke = 'SLOPE_STABILITY PASS'
    playable_dig_regression = 'PLAYABLE_DIG PASS'
    unpowered_soil_smoke = 'UNPOWERED_SOIL PASS'
    machine_visual_smoke = 'MACHINE_VISUAL PASS'
    earthworks_smoke = 'EARTHWORKS PASS'
    below_grade_smoke = 'BELOW_GRADE PASS'
    work_pad_access_smoke = 'WORK_PAD_ACCESS PASS'
    earthwork_machine_smoke = 'PHYSICAL_DIG PASS'
    hydraulic_smoke = 'HYDRAULIC_SMOKE PASS'
    sandbox_hook_smoke = 'SANDBOX_HOOK_PASS'
    block_kit_smoke = 'BLOCK_KIT PASS'
    block_traction_smoke = 'BLOCK_TRACTION PASS'
    trailer_load_smoke = 'TRAILER_LOAD PASS'
    block_yard_stock_smoke = 'BLOCK_STOCK PASS'
    grading_jobs_smoke = 'GRADING_JOBS PASS'
    machine_audio_smoke = 'MACHINE_AUDIO PASS'
    machine_sound_pack_smoke = 'MACHINE_SOUND_PACK PASS'
    site_fx_smoke = 'SITE_FX PASS'
    rear_blade_smoke = 'REAR_BLADE PASS'
    countryside_smoke = 'COUNTRYSIDE PASS'
    water_smoke = 'WATER PASS'
    cattle_smoke = 'CATTLE PASS'
    livestock_smoke = 'LIVESTOCK PASS'
    auger_smoke = 'AUGER PASS'
    tipper_smoke = 'TIPPER PASS'
    chain_limit_smoke = 'CHAIN_LIMIT PASS'
    site_memory_smoke = 'SITE_MEMORY PASS'
    overhang_smoke = 'OVERHANG PASS'
    fine_ground_smoke = 'FINE_GROUND PASS'
    trailer_block_unload_smoke = 'TRAILER_BLOCK_UNLOAD PASS'
    track_runaway_smoke = 'TRACK_RUNAWAY PASS'
    trailer_rest_smoke = 'TRAILER_REST PASS'
    sunken_recovery_smoke = 'SUNKEN_RECOVERY PASS'
    trailer_soil_visible_smoke = 'TRAILER_SOIL_VISIBLE PASS'
    boom_plant_smoke = 'BOOM_PLANT PASS'
    full_bucket_smoke = 'FULL_BUCKET PASS'
    mowing_smoke = 'MOWING_PASS'
    car_smoke = 'CAR PASS'
    damage_smoke = 'DAMAGE PASS'
    demolition_smoke = 'DEMOLITION PASS'
    structures_smoke = 'STRUCTURES PASS'
    hud_smoke = 'HUD PASS'
    gum_smoke = 'GUM PASS'
    grab_smoke = 'GRAB PASS'
}
# Most checks are well inside a minute. Two drive several seconds of real
# physics over and over and legitimately need longer, so they are named here
# rather than the limit being lifted for everything. The block kit runs a
# bench and then boots the whole sandbox on top of it. The demolition check
# lets a collapse and a timber stack settle, about 70 s of physics. The grab
# check fits the grab, works it through a dozen moves and lets each settle.
$longCases = @('machine_controls_smoke', 'block_kit_smoke',
    'trailer_block_unload_smoke', 'track_runaway_smoke', 'trailer_rest_smoke',
    'trailer_load_smoke', 'chain_limit_smoke', 'site_memory_smoke',
    'rigged_model_smoke', 'sunken_recovery_smoke',
    'trailer_soil_visible_smoke', 'boom_plant_smoke', 'full_bucket_smoke',
    'demolition_smoke', 'grab_smoke', 'structures_smoke', 'gum_smoke')
function Invoke-CheckedGodot([string]$Name, [string[]]$EngineArguments, [string]$Expected) {
    $log = Join-Path $outputDirectory ($Name + '.log')
    $arguments = @('--headless', '--path', ('"' + $PSScriptRoot + '"'),
        '--log-file', ('"' + $log + '"')) + $EngineArguments
    $process = Start-Process -FilePath $Godot -ArgumentList $arguments -PassThru -WindowStyle Hidden
    $limitMs = if ($longCases -contains $Name) { 300000 } else { 120000 }
    if (!$process.WaitForExit($limitMs)) {
        $process.Kill()
        throw "$Name exceeded its $($limitMs / 1000) second test limit. See $log"
    }
    $process.Refresh()
    $content = Get-Content -LiteralPath $log -Raw
    if ($process.ExitCode -ne 0 -or $content -match 'SCRIPT ERROR:|ERROR:|Parse Error:') {
        throw "$Name failed. See $log"
    }
    if ($Expected -and !$content.Contains($Expected)) { throw "$Name did not report success. See $log" }
    Write-Output "PASS $Name"
}
Invoke-CheckedGodot 'import' @('--editor', '--import', '--quit') ''
foreach ($case in $cases.GetEnumerator()) {
    Invoke-CheckedGodot $case.Key @('--script', "res://landworks/scripts/$($case.Key).gd") $case.Value
}
Write-Output "All integration checks passed. Logs: $outputDirectory"
# This suite does NOT include the 13-case field trial battery, and CI gates on
# it separately (godot-ci.yml, "Enforce measured physical behaviour"). A change
# to the track, tyre or hydraulic models passed everything here and still broke
# the pivot and clay cases, so say so rather than letting a green run here be
# read as a green CI.
Write-Output ''
Write-Output 'NOT COVERED HERE: the 13-case field trial battery (pivot drift, clay vs'
Write-Output 'hardpack, lift stalls, tow hitch). CI gates on it separately. After any'
Write-Output 'change to the track, tyre or hydraulic models, also run:'
Write-Output '    tools\windows\RUN_FIELD_TESTS_WINDOWS.bat'
