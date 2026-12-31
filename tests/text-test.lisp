(in-package #:app-package-backend-windows/tests)

(deftest the-service-definitions
  (with-fixture (dir temp-dir)
    (let ((app (full-application dir)))
      (ok (equal '((:name "hello-daemon"
                    :display-name "Hello daemon"
                    :description "Hello daemon"
                    :bin-path "hello.exe"
                    :arguments ("--serve")
                    :start-type "Automatic"
                    :account "NT AUTHORITY\\LocalService"
                    :dependencies ("Tcpip")
                    :environment (("HELLO_MODE" . "daemon"))
                    :recovery (:restart t :delay-seconds 5)))
                 (service-definitions app (amd64)))
          "the user-scope service is left out"))
    (let* ((service (make-service :name "svc" :entry-point "hello"
                                  :start :manual))
           (app (simple-application dir :services (list service))))
      (ok (equal '((:name "svc"
                    :display-name "svc"
                    :description nil
                    :bin-path "hello.exe"
                    :arguments ()
                    :start-type "Manual"
                    :account nil
                    :dependencies ()
                    :environment ()
                    :recovery nil))
                 (service-definitions app (amd64)))
          "defaults"))
    (let* ((service (make-service :name "svc" :entry-point "hello"
                                  :restart :always))
           (app (simple-application dir :services (list service)))
           (definition (first (service-definitions app (amd64)))))
      (ok (equal '(:restart t :delay-seconds nil) (getf definition :recovery))))
    (ok (null (service-definitions (simple-application dir) (amd64))))))

(deftest the-services-json
  (with-fixture (dir temp-dir)
    (let* ((text (services-json (full-application dir) (amd64)))
           (services (json-protocol:decode text))
           (service (elt services 0)))
      (ok (= 1 (length services)))
      (ok (equal "" (first (last (lines text)))) "ends with a newline")
      (flet ((field (name) (gethash name service)))
        (ok (equal "hello-daemon" (field "name")))
        (ok (equal "Hello daemon" (field "displayName")))
        (ok (equal "Hello daemon" (field "description")))
        (ok (equal "hello.exe" (field "binPath")))
        (ok (equalp #("--serve") (field "arguments")))
        (ok (equal "Automatic" (field "startType")))
        (ok (equal "NT AUTHORITY\\LocalService" (field "account")))
        (ok (equalp #("Tcpip") (field "dependencies")))
        (ok (equal "daemon" (gethash "HELLO_MODE" (field "environment"))))
        (ok (eq t (gethash "restart" (field "recovery"))))
        (ok (eql 5 (gethash "delaySeconds" (field "recovery"))))))
    (let* ((service (make-service :name "svc" :entry-point "hello"))
           (app (simple-application dir :services (list service)))
           (decoded (elt (json-protocol:decode (services-json app (amd64))) 0)))
      (ok (eq :null (gethash "account" decoded)))
      (ok (eq :null (gethash "recovery" decoded)))
      (ok (eq :null (gethash "description" decoded)))
      (ok (equalp #() (gethash "arguments" decoded)))
      (ok (zerop (hash-table-count (gethash "environment" decoded)))
          "an empty environment is an object, not an array"))
    (ok (null (services-json (simple-application dir) (amd64)))
        "no file without services")))

(deftest the-install-scripts
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (install (install-script app (amd64)))
           (uninstall (uninstall-script app (amd64))))
      (dolist (expected '("[switch]$Services"
                          "$PSScriptRoot"
                          "Hello.lnk"
                          "hello.ico"
                          "HKCU:\\Software\\Classes\\hello"
                          "URL Protocol"
                          "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run"
                          "services.json"
                          "New-Service"
                          "sc.exe failure"
                          "Write-Host configured"))
        (ok (search expected install) (format nil "install.ps1 has ~A" expected)))
      (ok (not (search "echo configured" install)) "hooks of other shells stay out")
      (ok (not (search "Write-Host removing" install)))
      (ok (< (search "New-Service" install) (search "Write-Host configured" install))
          "the user's hook follows the generated part")
      (dolist (expected '("[switch]$Services"
                          "Hello.lnk"
                          "HKCU:\\Software\\Classes\\hello"
                          "services.json"
                          "sc.exe delete"
                          "Write-Host removing"))
        (ok (search expected uninstall)
            (format nil "uninstall.ps1 has ~A" expected)))
      (ok (< (search "Write-Host removing" uninstall)
             (search "sc.exe delete" uninstall))
          "a pre-remove hook runs before the generated part")
      (ok (equal "" (first (last (lines install)))) "ends with a newline"))
    (let ((app (simple-application dir)))
      (ok (null (install-script app (amd64))) "nothing to install")
      (ok (null (uninstall-script app (amd64)))))
    (let* ((app (simple-application
                 dir :display-name "Hello"
                     :desktop-entry (make-desktop-entry)))
           (install (install-script app (amd64))))
      (ok (search "Hello.lnk" install))
      (ok (not (search "New-Service" install)) "no service part without services")
      (ok (not (search "CurrentVersion\\Run" install)))
      (ok (not (search "hello.ico" install)) "no icon without an icon set"))))

(deftest autostart-in-a-new-user-profile
  (with-fixture (dir temp-dir)
    (let* ((install (install-script (full-application dir) (amd64)))
           (made (search "New-Item -Path 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run' -Force"
                         install)))
      (ok made "the Run key is made: a new profile may not have it")
      (ok (search "if (-not (Test-Path -LiteralPath 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run'))"
                  install :end2 made)
          "only when it is missing: -Force empties a key that exists")
      (ok (search "Set-ItemProperty -LiteralPath 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run'"
                  install :start2 made)
          "before the value is written"))))

(deftest a-url-scheme-is-a-registry-key-name
  ;; uninstall.ps1 removes HKCU\Software\Classes\<scheme>: an empty scheme or
  ;; one with a backslash would name a key that is not the application's.
  (with-fixture (dir temp-dir)
    (dolist (scheme '("" "a\\b" "1x" "he llo" "*"))
      (let ((app (simple-application
                  dir :desktop-entry (make-desktop-entry
                                      :url-schemes (list scheme)))))
        (ok (equal '(:bad-url-scheme)
                   (mapcar #'problem-kind (application-problems app (amd64))))
            (format nil "~S is a problem" scheme))
        (ok (signals (install-script app (amd64)) 'invalid-application))
        (ok (signals (uninstall-script app (amd64)) 'invalid-application))))
    (let ((app (simple-application
                dir :desktop-entry (make-desktop-entry
                                    :url-schemes '("x-hello+v1.2")))))
      (ok (null (application-problems app (amd64)))))))
