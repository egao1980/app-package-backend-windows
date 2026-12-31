(in-package #:app-package-backend-windows)

;;; install.ps1 and uninstall.ps1, for Windows PowerShell 5.1 and PowerShell 7.
;;;
;;; A part is a cons of two texts: what installs one thing and what removes it.
;;; The scripts are the parts between the user's hooks. A description's values
;;; get into the text through PS only; the service part has none, it reads
;;; services.json.

(defun ps (string)
  "STRING as a PowerShell literal. PowerShell takes the typographic single quotes
for the plain one, so they are doubled too."
  (with-output-to-string (out)
    (write-char #\' out)
    (loop for char across string
          do (when (member (char-code char) '(#x27 #x2018 #x2019 #x201A #x201B))
               (write-char char out))
             (write-char char out))
    (write-char #\' out)))

(defun ps-array (strings)
  (format nil "@(~{~A~^, ~})" (mapcar #'ps strings)))

(defun shortcut-file-name (application)
  "The Start Menu shortcut's name, with _ for what a file name cannot have."
  (format nil "~A.lnk"
          (substitute-if #\_
                         (lambda (char)
                           (or (find char "\\/:*?\"<>|") (< (char-code char) 32)))
                         (or (desktop-entry-name
                              (application-desktop-entry application))
                             (application-display-name application)))))

(defun shortcut-part (application program arguments)
  (let* ((entry (application-desktop-entry application))
         (link (format nil "(Join-Path ([Environment]::GetFolderPath('Programs')) ~A)"
                       (ps (shortcut-file-name application))))
         (comment (or (desktop-entry-comment entry)
                      (application-summary application))))
    (cons (format nil "$Link = (New-Object -ComObject WScript.Shell).CreateShortcut(~A)
$Link.TargetPath = ~A
$Link.Arguments = Format-Arguments ~A
$Link.WorkingDirectory = $Root
~@[$Link.IconLocation = Join-Path $Root ~A
~]~@[$Link.Description = ~A
~]$Link.Save()
"
                  link program arguments
                  (and (application-icons application)
                       (ps (icon-file-name application)))
                  (and comment (ps comment)))
          (format nil "$Link = ~A
if (Test-Path -LiteralPath $Link) { Remove-Item -LiteralPath $Link -Force }
"
                  link))))

(defun url-scheme-part (scheme application program arguments)
  (let ((key (ps (format nil "HKCU:\\Software\\Classes\\~A" scheme))))
    (cons (format nil "$Key = ~A
New-Item -Path \"$Key\\shell\\open\\command\" -Force | Out-Null
Set-ItemProperty -LiteralPath $Key -Name '(default)' -Value ~A
Set-ItemProperty -LiteralPath $Key -Name 'URL Protocol' -Value ''
Set-ItemProperty -LiteralPath \"$Key\\shell\\open\\command\" -Name '(default)' -Value ((Format-CommandLine ~A ~A) + ' \"%1\"')
"
                  key
                  (ps (format nil "URL:~A" (application-display-name application)))
                  program arguments)
          (format nil "$Key = ~A
if (Test-Path -LiteralPath $Key) { Remove-Item -LiteralPath $Key -Recurse -Force }
"
                  key))))

(defun autostart-part (application program arguments)
  (let* ((key "'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run'")
         (value (format nil "-LiteralPath ~A -Name ~A"
                        key (ps (application-name application)))))
    ;; A new user profile may have no Run key. New-Item -Force empties one that exists.
    (cons (format nil "if (-not (Test-Path -LiteralPath ~A)) { New-Item -Path ~:*~A -Force | Out-Null }~%~
                       Set-ItemProperty ~A -Value (Format-CommandLine ~A ~A)~%"
                  key value program arguments)
          (format nil "Remove-ItemProperty ~A -ErrorAction SilentlyContinue~%"
                  value))))

;; ConvertFrom-Json of 5.1 returns an array as one object: assigned to a variable
;; first, it is the array in both PowerShells.
(defparameter *services-part*
  (cons "if ($Services) {
    $Definitions = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $Root 'services.json') | ConvertFrom-Json
    foreach ($Service in $Definitions) {
        if (Get-Service -Name $Service.name -ErrorAction SilentlyContinue) {
            throw \"The service $($Service.name) exists already. Run uninstall.ps1 -Services first.\"
        }
    }
    foreach ($Service in $Definitions) {
        $Parameters = @{
            Name = $Service.name
            DisplayName = $Service.displayName
            BinaryPathName = Format-CommandLine (Join-Path $Root $Service.binPath) $Service.arguments
            StartupType = $Service.startType
        }
        if ($Service.description) { $Parameters.Description = $Service.description }
        if (@($Service.dependencies).Count -gt 0) { $Parameters.DependsOn = $Service.dependencies }
        New-Service @Parameters | Out-Null
        if ($Service.account) {
            & sc.exe config $Service.name obj= $Service.account | Out-Null
            if ($LASTEXITCODE -ne 0) { throw \"sc.exe config $($Service.name) obj= $($Service.account) failed with exit code $LASTEXITCODE.\" }
        }
        if ($Service.recovery) {
            $Delay = [int](1000 * $Service.recovery.delaySeconds)
            & sc.exe failure $Service.name reset= 86400 actions= \"restart/$Delay/restart/$Delay/restart/$Delay\" | Out-Null
            if ($LASTEXITCODE -ne 0) { throw \"sc.exe failure $($Service.name) failed with exit code $LASTEXITCODE.\" }
        }
        $Environment = @($Service.environment.PSObject.Properties | ForEach-Object { $_.Name + '=' + $_.Value })
        if ($Environment.Count -gt 0) {
            New-ItemProperty -LiteralPath \"HKLM:\\SYSTEM\\CurrentControlSet\\Services\\$($Service.name)\" -Name 'Environment' -PropertyType MultiString -Value ([string[]]$Environment) -Force | Out-Null
        }
    }
}
"
        "if ($Services) {
    $Definitions = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $Root 'services.json') | ConvertFrom-Json
    foreach ($Service in $Definitions) {
        if (Get-Service -Name $Service.name -ErrorAction SilentlyContinue) {
            Stop-Service -Name $Service.name -Force -ErrorAction SilentlyContinue
            & sc.exe delete $Service.name | Out-Null
            if ($LASTEXITCODE -ne 0) { throw \"sc.exe delete $($Service.name) failed with exit code $LASTEXITCODE.\" }
        }
    }
}
")
  "The registration of the services in services.json, and its removal.")

(defparameter *script-start*
  "param([switch]$Services)
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
")

(defparameter *elevation-check*
  "if ($Services) {
    $Principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw '-Services needs an elevated PowerShell (Run as administrator). Nothing was changed.'
    }
}
"
  "Runs before anything else, so that a refusal leaves nothing half done.")

(defparameter *command-line-functions*
  "# Quotes words the way Windows programs split their command line.
function Format-Arguments([string[]]$Words) {
    $Quoted = foreach ($Word in $Words) {
        if ($Word -and $Word -notmatch '[\\s\"]') { $Word }
        else { '\"' + (($Word -replace '(\\\\*)\"', '$1$1\\\"') -replace '(\\\\+)\\z', '$1$1') + '\"' }
    }
    return $Quoted -join ' '
}
function Format-CommandLine([string]$Program, [string[]]$Words) {
    return ('\"' + $Program + '\" ' + (Format-Arguments $Words)).TrimEnd()
}
")

(defun parts (application backend)
  "The parts APPLICATION needs, in the order install.ps1 runs them."
  (let ((entry (application-desktop-entry application))
        (primary (application-primary-entry-point application)))
    (append
     (when entry
       (unless primary
         (invalid application backend :missing-entry-point application
                  "the desktop entry has no entry point to start"))
       (let ((program (format nil "(Join-Path $Root ~A)"
                              (ps (program-path primary application backend))))
             (arguments (ps-array (entry-point-arguments primary))))
         (append
          (list (shortcut-part application program arguments))
          (loop for scheme in (desktop-entry-url-schemes entry)
                          unless (url-scheme-name-p scheme)
                            do (invalid application backend :bad-url-scheme entry
                                        (format nil "~S is not a URL scheme name" scheme))
                          collect (url-scheme-part scheme application program arguments))
          (when (desktop-entry-autostart entry)
            (list (autostart-part application program arguments))))))
     (when (system-services application)
       (list *services-part*)))))

(defun hooks (application phase)
  "The texts of the PowerShell hooks of PHASE, each ending in one newline."
  (loop for hook in (application-hooks application)
        when (and (eq (hook-phase hook) phase)
                  (eq (hook-shell hook) :powershell))
          collect (format nil "~A~%"
                          (string-right-trim '(#\Return #\Newline)
                                             (hook-script hook)))))

(defun script (application before functions parts after)
  "The script that runs the texts PARTS between the hooks of the phases BEFORE and
AFTER, or NIL when there are neither. FUNCTIONS is what the parts call. Windows
PowerShell reads a file as UTF-8 only when it starts with a byte-order mark: it
is there when a character needs it."
  (let ((body (append (hooks application before) parts (hooks application after))))
    (when body
      (let ((text (format nil "~A~@[~A~]~@[~A~]~{~A~}" *script-start*
                          (and (system-services application) *elevation-check*)
                          (and parts functions)
                          body)))
        (if (every (lambda (char) (< (char-code char) 128)) text)
            text
            (format nil "~C~A" (code-char #xFEFF) text))))))

(defun install-script (application backend)
  "The text of install.ps1, or NIL when there is nothing to do. For the current
user it makes a Start Menu shortcut, URL schemes and the autostart value of the
desktop entry; with -Services, which needs elevation, it registers the services
in services.json. The user's PowerShell hooks run first (:pre-install) and last
(:post-install). Signals INVALID-APPLICATION when the desktop entry has no
program to start."
  (check-type backend windows-portable-backend)
  (script application :pre-install *command-line-functions*
          (mapcar #'car (parts application backend)) :post-install))

(defun uninstall-script (application backend)
  "The text of uninstall.ps1, or NIL when there is nothing to do. It removes what
the install script made, last thing first; the services only with -Services. The
user's PowerShell hooks run first (:pre-remove) and last (:post-remove)."
  (check-type backend windows-portable-backend)
  (script application :pre-remove nil
          (reverse (mapcar #'cdr (parts application backend))) :post-remove))
