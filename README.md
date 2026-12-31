# app-package-backend-windows

Portable Windows folders and zips for [app-package-protocol](https://github.com/egao1980/app-package-protocol): describe an application once, get a folder with its executable, icon, install scripts and Windows service definitions, zipped or not. Everything is written in Lisp, so a package can be built on any OS. Only the executable inside has to be a Windows one.

## Load

```lisp
(asdf:load-system "app-package-backend-windows")
(asdf:load-system "compression-backend-chipz") ; a deflate codec, for the zip
(asdf:load-system "image-backend-lisp")        ; a PNG codec, when there are icons
```

The codecs are your choice: any compression-protocol and image-protocol backends will do. `services.json` needs no JSON backend.

## Example

A windowed program with a Start Menu entry, a URL scheme and a service. The payload here is the running SBCL, so the example works as it is in SBCL on Windows; a real one is usually the directory that `cl-repo bundle` writes, `(make-payload :source #p"dist/hello/" :role :program)`.

```lisp
(defpackage #:my-packaging
  (:use #:cl #:app-package-protocol #:app-package-backend-windows))
(in-package #:my-packaging)

(defparameter *app*
  (make-application
   :name "hello" :version "1.2.3" :display-name "Hello" :summary "Says hello"
   :payloads (list (make-payload :source (pathname sb-ext:*runtime-pathname*)
                                 :role :program :destination "hello.exe"))
   :entry-points (list (make-entry-point :name "hello" :executable "hello"
                                         :kind :gui))
   :desktop-entry (make-desktop-entry :url-schemes '("hello"))
   :services (list (make-service :name "hello-daemon" :entry-point "hello"
                                 :arguments '("--serve") :restart :on-failure
                                 :after '(:network)))))

(defparameter *backend* (make-windows-portable-backend :architecture "amd64"))

(validate-application *app* *backend*)          ; => T

(service-definitions *app* *backend*)
;; => ((:NAME "hello-daemon" :DISPLAY-NAME "hello-daemon" :DESCRIPTION NIL
;;      :BIN-PATH "hello.exe" :ARGUMENTS ("--serve") :START-TYPE "Automatic"
;;      :ACCOUNT NIL :DEPENDENCIES ("Tcpip") :ENVIRONMENT NIL
;;      :RECOVERY (:RESTART T :DELAY-SECONDS NIL)))

(defparameter *result*
  (build-package *app* *backend* :output-directory #p"dist/"))

(file-namestring (package-result-path *result*))
;; => "hello-1.2.3-windows-amd64.zip"

(package-result-paths *result*)
;; => ("hello-1.2.3-windows-amd64"
;;     "hello-1.2.3-windows-amd64/app-package.sexp"
;;     "hello-1.2.3-windows-amd64/hello.exe"
;;     "hello-1.2.3-windows-amd64/install.ps1"
;;     "hello-1.2.3-windows-amd64/services.json"
;;     "hello-1.2.3-windows-amd64/uninstall.ps1")
```

The same description always gives the same bytes: dates in the zip are fixed.

## The backend

`(make-windows-portable-backend &key architecture (archive :zip))`

`architecture` is a string such as `"amd64"` or `"arm64"`; the default is this machine's. With `:archive :zip` the package is a zip of the folder; with `:archive nil` it is the folder. `windows-portable-backend-archive` reads it.

`(root-directory-name application backend)` is the folder's name, `<name>-<version>-windows-<architecture>`. In it:

| Payload role | Directory |
|------|-----------|
| `:program`, `:library`, `:helper` | the folder itself, DLLs beside the executable |
| `:resource` | `resources/` |
| `:documentation` | `doc/` |
| `:license` | `licenses/` |
| `:configuration` | `config/` |
| `:data` | `data/` |

An existing package is the protocol's `package-exists`. When you replace a folder (`:overwrite t`), files of the older build that the new one does not have stay in it.

## What is generated

| From | Files |
|------|-------|
| A `:gui` entry point | nothing when `cl-repo bundle --gui` built its executable: it is packaged as it is. [An executable from elsewhere](#gui-programs) gets the GUI subsystem |
| The icon set | `<name>.ico` with 16 24 32 48 64 128 256, up to the largest source |
| Services of `:system` scope | `services.json` |
| The desktop entry, the services, `:powershell` hooks | `install.ps1` and `uninstall.ps1`, each only when it has something to do |

### GUI programs

Windows opens no console window for an executable of the GUI subsystem. Build one with `cl-repo` 0.57.0 or later, `cl-repo bundle --gui` or `(bundle-application "hello" :gui t)`. The backend reads `bundle.sexp` beside it:

- a GUI program is packaged unchanged;
- a console program for a `:gui` entry point is the problem `:console-bundle`. Build it again with `--gui`: that also gives the program standard streams it can write to without a console.

An executable without a `bundle.sexp`, from another tool or an older `cl-repo`, has the subsystem field changed in its packaged copy. The source file is not changed. Two entry points on one executable share this: one `:gui` makes the file GUI.

### The scripts

They are written for Windows PowerShell 5.1 and PowerShell 7, and take their paths from the folder they are in:

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1             # for the current user
powershell -ExecutionPolicy Bypass -File install.ps1 -Services   # also the services; elevated
```

`install.ps1` makes a Start Menu shortcut to the first entry point, registers the URL schemes under `HKCU:\Software\Classes` and, for a desktop entry with `:autostart`, writes a value in the user's `Run` key. `-Services` also registers the services of `services.json`; without elevation it stops before it changes anything. `uninstall.ps1` removes the same things, the services with `-Services`. The user's part runs with `-Services` too, for the account PowerShell runs as: elevate the same user, not another one.

Hooks of shell `:powershell` run first (`:pre-install`, `:pre-remove`) and last (`:post-install`, `:post-remove`). Hooks for other shells are ignored. Moving the folder breaks the shortcut and the registrations: run `install.ps1` again, and for services `uninstall.ps1 -Services` before the move.

### Services

A service becomes `New-Service` with its command line (the entry point's arguments, then the service's), start type, description and dependencies (`:network` is `Tcpip`), then:

- an account is set with `sc.exe config obj=`. This suits built-in accounts such as `NT AUTHORITY\LocalService`. An account that needs a password is not supported: the description has no place for one;
- `:on-failure` and `:always` are the same recovery action, a restart after the delay (at once without one);
- the environment is the `Environment` value of the service's registry key.

**A service program must answer the Windows service control manager.** A plain console program registered this way is listed and can be configured, but stops with error 1053 when it is started. This backend writes and registers the definition only.

## The generated files as data and strings

To look at a file or test it without unpacking a package:

| Function | Returns |
|----------|---------|
| `(service-definitions application backend)` | one property list per service of `:system` scope |
| `(services-json application backend)` | the text of `services.json`, or NIL without such services |
| `(install-script application backend)`, `(uninstall-script application backend)` | the text of a script, or NIL when it has nothing to do |
| `(pe-subsystem octets)` | `:console`, `:gui`, another keyword or a number; NIL when the octets are not a PE image |
| `(set-pe-subsystem octets kind)` | a copy of the executable with that subsystem; an error when it is not a PE image |

## Problems and capabilities

`validate-application` and `build-package` signal the protocol's `invalid-application`. Besides the protocol's own problems it can hold `:not-a-pe-executable`: the file of an entry point is not a Windows executable; and `:console-bundle`: a `:gui` entry point runs a program that `cl-repo bundle` built without `--gui`. Staging, the scripts and the service functions signal the same error when there is no executable to run, for example for a service that names an unknown entry point.

What the backend cannot express gives a warning and is left out: commands on the PATH, file associations (Windows associates by file extension, the description has MIME types), services of `:user` scope, a service's working directory and log file, OS requirements, and signing.

## Develop

```sh
cl-repo test
```

## Checking a package

CI (job `install`, Windows) saves a small SBCL executable with `scripts/sample-program.lisp`, builds `scripts/sample-package.lisp`'s zip around it, expands it, checks that the packaged executable has the GUI subsystem and runs, then runs `scripts/check-windows.ps1` under Windows PowerShell 5.1 and under PowerShell 7: `install.ps1 -Services`, the shortcut, the URL scheme, the `Run` value and each registered service compared with `services.json` (binary path with quoted arguments, start type, dependency, recovery, environment), then `uninstall.ps1 -Services` and a check that everything is gone. That script registers services and writes the registry, so it refuses to run outside CI.

A URL scheme that is not a URI scheme name (a letter, then letters, digits, `+`, `-`, `.`) is the problem `:bad-url-scheme`: the scheme becomes a registry key name that `uninstall.ps1` removes.

