# Style guide

PowerShell: verb-noun functions, explicit native exit-code handling, scoped globals only for profile integration, no unrelated profile rewrites. C#: explicit Win32 signatures, bounded activation loops and no PowerShell runspace dependency in the callback. JSON: two-space indentation, defaults documented. Shell: POSIX quoting, preserve arguments, LF line endings. Diagnostics: stable key=value fields, no sensitive contents. Test changes in isolation and update milestone evidence before release.
