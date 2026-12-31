(defpackage #:app-package-backend-windows/tests
  (:use #:cl #:rove #:app-package-protocol #:app-package-backend-windows)
  (:import-from #:rove-fixtures #:deffixture #:with-fixture #:yield))

(in-package #:app-package-backend-windows/tests)

(defvar *directory-counter* 0)

(deffixture temp-dir ()
  (let ((dir (merge-pathnames
              (format nil "app-package-windows-test-~36R-~D/"
                      (random (expt 36 8)) (incf *directory-counter*))
              (uiop:temporary-directory))))
    (ensure-directories-exist dir)
    (yield dir)
    (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore)))

(defun ascii (string)
  (map '(vector (unsigned-byte 8)) #'char-code string))

(defun text (octets)
  (map 'string #'code-char octets))

(defun write-file (directory relative content)
  (let ((path (merge-pathnames relative directory)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (write-sequence (if (stringp content) (ascii content) content) out))
    path))

(defun file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((data (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence data in)
      data)))

(defun png (side)
  (image-protocol:encode-image
   (image-protocol:make-image
    :width side :height side :format :rgba
    :pixels (make-array (* 4 side side) :element-type '(unsigned-byte 8)
                                        :initial-element 128))
   :png))

(defun lines (string)
  "STRING's lines. The text must end with a newline: the last element is \"\"."
  (uiop:split-string string :separator '(#\Newline)))

(defun pe (subsystem)
  "The smallest thing with a PE header: 256 octets, the DOS header's e_lfanew
(at #x3C) pointing at the signature at #x80, a COFF header of 20 octets, then
an optional header (PE32+) whose subsystem field (offset 68) is SUBSYSTEM."
  (let ((image (make-array 256 :element-type '(unsigned-byte 8)
                               :initial-element 0)))
    (setf (aref image 0) (char-code #\M)
          (aref image 1) (char-code #\Z)
          (aref image #x3C) #x80
          (aref image #x80) (char-code #\P)
          (aref image #x81) (char-code #\E)
          ;; optional header magic, PE32+
          (aref image (+ #x80 24)) #x0B
          (aref image (+ #x80 25)) #x02
          (aref image (+ #x80 24 68)) subsystem)
    image))

(defun make-dist (directory &key (program (pe 3)))
  (write-file directory "dist/hello.exe" program)
  (write-file directory "dist/libfoo.dll" "MZ")
  (write-file directory "www/index.html" "<h1>hello</h1>")
  directory)

(defun manifest-text (application-type)
  "The bundle.sexp that cl-repo bundle writes for make-dist's dist/."
  (with-standard-io-syntax
      (prin1-to-string
       `(:bundle-format 1 :name "hello" :system "hello" :version "1.2.3"
         :executable "hello.exe" :application-type ,application-type
         :os "windows" :arch "amd64" :lisp (:type "SBCL" :version "2.6.11")
         :libraries ("libfoo.dll") :helpers nil :data nil :licenses nil))))

(defun simple-application (directory &rest overrides)
  "One console entry point."
  (make-dist directory)
  (apply #'make-application
         (append overrides
                 (list :name "hello" :version "1.2.3"
                       :payloads (list (make-payload
                                        :source (merge-pathnames "dist/" directory)
                                        :role :program))
                       :entry-points (list (make-entry-point
                                            :name "hello"
                                            :executable "hello"))))))

(defun daemon-service ()
  (make-service :name "hello-daemon" :description "Hello daemon"
                :entry-point "hello" :arguments '("--serve")
                :restart :on-failure :restart-delay 5
                :user "NT AUTHORITY\\LocalService"
                :environment '(("HELLO_MODE" . "daemon"))
                :after '(:network)))

(defun agent-service ()
  (make-service :name "hello-agent" :entry-point "hello" :scope :user))

(defun full-application (directory)
  "A GUI application with icons, a desktop entry, a service, hooks, and things
a portable folder cannot express: a command on the PATH, a user service."
  (simple-application
   directory
   :display-name "Hello" :identifier "org.example.hello"
   :vendor "Example Org" :summary "Says hello"
   :payloads (list (make-payload :source (merge-pathnames "dist/" directory)
                                 :role :program)
                   (make-payload :source (merge-pathnames "www/" directory)
                                 :role :resource :destination "www/")
                   (make-payload :source "key=value" :role :configuration
                                 :destination "app.conf"))
   :entry-points (list (make-entry-point :name "hello" :executable "hello"
                                         :kind :gui)
                       (make-entry-point :name "helloctl" :executable "hello"
                                         :arguments '("--ctl") :on-path t))
   :icons (make-icon-set :sources (list (png 64)))
   :desktop-entry (make-desktop-entry :url-schemes '("hello") :autostart t)
   :services (list (daemon-service) (agent-service))
   :hooks (list (make-hook :phase :post-install :shell :sh
                           :script "echo configured")
                (make-hook :phase :post-install :shell :powershell
                           :script "Write-Host configured")
                (make-hook :phase :pre-remove :shell :powershell
                           :script "Write-Host removing"))))

(defun amd64 (&rest options)
  (apply #'make-windows-portable-backend :architecture "amd64" options))

(defmacro quietly (&body body)
  "BODY with the unsupported-feature warnings muffled."
  `(handler-bind ((unsupported-feature #'muffle-warning))
     ,@body))
