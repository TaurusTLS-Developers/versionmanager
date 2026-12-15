# versionmanager

versionmanager is an internal solution that manages the packages for the TaurusTLS project.  It does the following:

- Reads a `configuration .ini` file for information about the packages including version information, product name, copyright, product name, and company name from the versionmanager.ini file in the configuation directory.

- Increments the build number in the version information or if specified, uses a particular version.

- Iterates through the files in a `Source` and `Source\Design` directory obtaining a run-time and design-time list of units.  For run-time files, the files listed in the `excludes.txt` are not included in the list.  For design-time packages, the file searched for a "`Register`" procedure which is noted in a third list.

- Replaces a specific string with a properly formatted list of files for particular formats.

- Replaces particular string with information about the packages that was obtained earlier.  These files are written to the packages file system hierarchy.

- Writes a new `TaurusTLS_Vers.inc` file in the Source directory with version information and package information that appears in the Lazaurus or RAD Studio IDE's.

- Writes the `version.txt` file in the root directory with the current date and time plus the followed by the package version.

- Updates the `versionmanager.ini` file.

## Parameters

1. Root directory for the TaurusTLS source-code.  This should have a `Packages`, `Source` and `Source\Design` subdirectory hierarchy.

2. Directory where the package templates are located.  This should mirror the hierarchy described in the first item in this list.

3. Configuration files directory.  This includes the `versionmanager.ini` file and `excludes.txt` files.

4. On optional version number in the form, `major.minor.release.build`.

   ## Sample versionmanager.ini file

```
[Version]
major=1
minor=1
release=0
build=61
[Company]
Name=TaurusTLS Developers
[Copyright]
Notice=Copyright (c) 2026 TaurusTLS Developers.  All Rights Reserved.
[Product]
Name=TaurusTLS
```
