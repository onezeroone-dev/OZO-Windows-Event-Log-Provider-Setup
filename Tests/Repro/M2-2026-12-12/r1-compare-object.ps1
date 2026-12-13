"== $($PSVersionTable.PSVersion)"
$a = 'QUJD'; $b = 'WFla'
'differ  -eq $true : ' + [Boolean]((Compare-Object -ReferenceObject $a -DifferenceObject $b) -eq $true)
'same    -eq $true : ' + [Boolean]((Compare-Object -ReferenceObject $a -DifferenceObject $a) -eq $true)
'case-only diff (QUJD vs qujd), [Boolean](Compare-Object): ' + [Boolean](Compare-Object -ReferenceObject 'QUJD' -DifferenceObject 'qujd')
# Manifest: here-string vs Get-Content of the file the script itself writes with Out-File
$tmp = Join-Path $env:TEMP 'ozo-wel-m2-review\r1-manifest.man'
$xml = "<a>`n`t<b/>`n</a>"
$xml | Out-File -FilePath $tmp
$diff = Compare-Object -ReferenceObject $xml -DifferenceObject (Get-Content -Path $tmp)
'identical manifest, [Boolean](Compare-Object string vs Get-Content lines): ' + [Boolean]$diff + "  (diff count $(@($diff).Count))"
'Out-File encoding first bytes: ' + (([IO.File]::ReadAllBytes($tmp)[0..1] | ForEach-Object { '{0:X2}' -f $_ }) -join ' ')
'Get-Content -Raw round trip equal (-ceq, trimmed): ' + ((Get-Content -LiteralPath $tmp -Raw).TrimEnd() -ceq $xml.TrimEnd())
