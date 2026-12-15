# SPDX-License-Identifier: Apache-2.0
# Compare single requests with four consecutive seeds at 1024 x 1024.
[CmdletBinding()]
param(
  [string]$Cli = '',
  [string]$OutputDirectory = '',
  [ValidateRange(1, 10)][int]$Rounds = 3
)
& (Join-Path $PSScriptRoot 'benchmark-image-int8.ps1') -Model flux3 @PSBoundParameters
