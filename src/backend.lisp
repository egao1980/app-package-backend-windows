(in-package #:app-package-backend-windows)

(defclass windows-portable-backend (package-backend)
  ((archive :initarg :archive :initform :zip
            :reader windows-portable-backend-archive
            :documentation ":ZIP, or NIL for the folder itself."))
  (:documentation "Writes portable Windows folders, zipped or not. See
MAKE-WINDOWS-PORTABLE-BACKEND."))

(setf (documentation 'windows-portable-backend-archive 'function)
      "How BACKEND writes the package: :ZIP, or NIL for the folder itself.")

(defun make-windows-portable-backend (&key architecture (archive :zip))
  "A backend that writes a portable Windows folder for ARCHITECTURE, a string such
as \"amd64\" (NIL: this machine's). ARCHIVE is :ZIP for a zip of the folder, NIL
for the folder."
  (check-type architecture (or null string))
  (check-type archive (member :zip nil))
  (apply #'make-instance 'windows-portable-backend :archive archive
         (when architecture (list :architecture architecture))))

(defmethod backend-format ((backend windows-portable-backend)) :windows-portable)

(defmethod backend-os ((backend windows-portable-backend)) :windows)

(defmethod backend-capabilities ((backend windows-portable-backend))
  '(:console-entry-point :gui-entry-point :icons :desktop-entry :url-schemes
    :autostart :service-system-scope :service-restart :service-restart-delay
    :service-user-account :service-environment :service-dependencies
    :install-hooks))

(defun root-directory-name (application backend)
  "The name of the folder that holds everything:
<name>-<version>-windows-<architecture>."
  (check-type backend windows-portable-backend)
  (format nil "~A-~A-windows-~A" (application-name application)
          (application-version application) (backend-architecture backend)))

(defun in-root (application backend path)
  "PATH, relative to the folder, as a path of the install tree."
  (format nil "~A/~A" (root-directory-name application backend) path))

(defun icon-file-name (application)
  (format nil "~A.ico" (application-name application)))

(defmethod role-directory ((backend windows-portable-backend) application role)
  (in-root application backend
           (ecase role
             ((:program :library :helper) "")
             (:resource "resources/")
             (:documentation "doc/")
             (:license "licenses/")
             (:configuration "config/")
             (:data "data/"))))

(defmethod package-file-name (application (backend windows-portable-backend))
  (format nil "~A~:[~;.zip~]" (root-directory-name application backend)
          (windows-portable-backend-archive backend)))

;;; Problems

(defun problem (kind subject message)
  (make-condition 'application-problem :kind kind :subject subject
                                       :message message))

(defun invalid (application backend kind subject message)
  "Signal the protocol's error for a description that has nothing to run."
  (error 'invalid-application
         :application application :backend backend
         :problems (list (problem kind subject message))))

(defun url-scheme-name-p (scheme)
  "True when SCHEME is a URI scheme name (RFC 3986): a letter, then letters,
digits, +, - or dots.  Nothing else may become a registry key name: the
uninstall script removes the key HKCU\\Software\\Classes\\<scheme>, so an
empty scheme or one with a backslash would name a key that is not ours."
  (and (stringp scheme)
       (plusp (length scheme))
       (alpha-char-p (char scheme 0))
       (every (lambda (char)
                (and (< (char-code char) 128)
                     (or (alphanumericp char) (find char "+-."))))
              scheme)))

(defun bad-url-schemes (application)
  (let ((entry (application-desktop-entry application)))
    (when entry
      (remove-if #'url-scheme-name-p (desktop-entry-url-schemes entry)))))

(defun staged-executable (tree entry-point application backend)
  "The entry in TREE of the file ENTRY-POINT runs, or NIL."
  (let ((path (entry-point-path entry-point application backend)))
    (and path (tree-entry tree path))))

;; Only BACKEND is specialised, so the protocol's own problems come first. A
;; missing source or a duplicate path is one of those: staging goes on past it.
(defmethod application-problems append
  (application (backend windows-portable-backend))
  (let ((tree (handler-bind ((missing-payload-source #'continue)
                             (duplicate-tree-path #'continue))
                (stage-payloads application backend))))
    (append
     (loop for entry-point in (application-entry-points application)
           for entry = (staged-executable tree entry-point application backend)
           when (and entry (null (pe-subsystem (tree-entry-octets entry))))
             collect (problem :not-a-pe-executable entry-point
                              (format nil "~A is not a Windows executable (a PE image)"
                                      (tree-entry-path entry))))
     (loop for entry-point in (application-entry-points application)
           for bundle = (and (eq :gui (entry-point-kind entry-point))
                             (entry-point-bundle entry-point application backend))
           when (and bundle (eq :console (getf bundle :application-type)))
             collect (problem :console-bundle entry-point
                              (format nil "~A is a console program; build it with ~
                                           `cl-repo bundle --gui` (bundle-application ~
                                           with :gui t)"
                                      (getf bundle :executable))))
     (loop for scheme in (bad-url-schemes application)
           collect (problem :bad-url-scheme (application-desktop-entry application)
                            (format nil "~S is not a URL scheme name" scheme))))))
