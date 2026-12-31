;;;; Builds dist/sample/apkg-sample-1.0.0-windows-<arch>.zip around the
;;;; executable named by SAMPLE_PROGRAM (scripts/sample-program.lisp saves
;;;; one): a GUI entry point, an icon, a desktop entry with a URL scheme and
;;;; autostart, two services and hooks.  CI expands it, runs it, and installs
;;;; and removes it with the generated scripts: .github/workflows/test.yml and
;;;; scripts/check-windows.ps1.
;;;;
;;;;   cl-repo run -- sbcl --non-interactive --load scripts/sample-package.lisp

(require "asdf")
(asdf:load-system "app-package-backend-windows")
(asdf:load-system "compression-backend-chipz")
(asdf:load-system "image-backend-lisp")

(defpackage #:apkg-sample
  (:use #:cl #:app-package-protocol #:app-package-backend-windows))

(in-package #:apkg-sample)

(defun icon (side)
  (image-protocol:encode-image
   (image-protocol:make-image
    :width side :height side :format :rgba
    :pixels (make-array (* 4 side side) :element-type '(unsigned-byte 8)
                                        :initial-element 160))
   :png))

(defparameter *application*
  (make-application
   :name "apkg-sample" :version "1.0.0" :display-name "Packaging sample"
   :identifier "org.cl-stack.apkg-sample"
   :summary "Sample package written by app-package-backend-windows"
   :payloads (list (make-payload
                    :source (uiop:parse-native-namestring
                             (or (uiop:getenv "SAMPLE_PROGRAM")
                                 (error "Set SAMPLE_PROGRAM to an executable.")))
                    :role :program :destination "apkg-sample.exe")
                   (make-payload :source "greeting=hello" :role :configuration
                                 :destination "sample.conf"))
   :entry-points (list (make-entry-point :name "apkg-sample"
                                         :executable "apkg-sample" :kind :gui))
   :icons (make-icon-set :sources (list (icon 256)))
   :desktop-entry (make-desktop-entry :url-schemes '("apkg-sample")
                                      :autostart t)
   :services (list (make-service :name "apkg-sample-one"
                                 :description "Packaging sample one"
                                 :entry-point "apkg-sample"
                                 :arguments '("--serve" "two words" "a\"quote")
                                 :start :manual
                                 :restart :on-failure :restart-delay 5
                                 :environment '(("APKG_SAMPLE_MODE" . "service")
                                                ("APKG_SAMPLE_DATE" . "2026-01-02"))
                                 :after '(:network))
                   (make-service :name "apkg-sample-two"
                                 :entry-point "apkg-sample"
                                 :arguments '("--serve")))
   :hooks (list (make-hook :phase :post-install :shell :powershell
                           :script "Write-Host 'apkg-sample installed'")
                (make-hook :phase :pre-remove :shell :powershell
                           :script "Write-Host 'apkg-sample removing'"))))

(let* ((architecture (or (uiop:getenv "SAMPLE_ARCHITECTURE") "amd64"))
       (result (build-package *application*
                              (make-windows-portable-backend
                               :architecture architecture)
                              :output-directory (merge-pathnames "dist/sample/"
                                                                 (uiop:getcwd))
                              :overwrite t)))
  (format t "~A~%~D bytes, sha256 ~A~%"
          (package-result-path result) (package-result-size result)
          (package-result-checksum result)))
