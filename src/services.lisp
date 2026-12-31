(in-package #:app-package-backend-windows)

;;; The Windows services of an application, as data and as services.json.

(defun program-path (entry-point application backend)
  "The file ENTRY-POINT runs, as a Windows path relative to the folder."
  (let ((path (or (entry-point-path entry-point application backend)
                  (invalid application backend :missing-executable entry-point
                           (format nil "no :program payload holds the executable ~A"
                                   (entry-point-executable entry-point)))))
        (root (in-root application backend "")))
    (substitute #\\ #\/ (subseq path (length root)))))

(defun system-services (application)
  "The services Windows can have: it has none of a user's own."
  (remove :system (application-services application)
          :key #'service-scope :test-not #'eq))

(defun service-program (service application backend)
  "The entry point SERVICE runs."
  (or (find (service-entry-point service) (application-entry-points application)
            :key #'entry-point-name :test #'equal)
      (invalid application backend :unknown-entry-point service
               (format nil "there is no entry point named ~A"
                       (service-entry-point service)))))

(defun service-definition (service application backend)
  (let ((program (service-program service application backend)))
    (list :name (service-name service)
          :display-name (or (service-description service) (service-name service))
          :description (service-description service)
          :bin-path (program-path program application backend)
          :arguments (append (entry-point-arguments program)
                             (service-arguments service))
          :start-type (ecase (service-start service)
                        (:auto "Automatic")
                        (:manual "Manual"))
          :account (service-user service)
          :dependencies (loop for element in (service-after service)
                              collect (if (eq element :network)
                                          "Tcpip"
                                          (string element)))
          :environment (service-environment service)
          :recovery (unless (eq (service-restart service) :never)
                      (list :restart t
                            :delay-seconds (service-restart-delay service))))))

(defun service-definitions (application backend)
  "The Windows services of APPLICATION, one property list per service of system
scope: :name :display-name :description :bin-path (relative to the folder)
:arguments (the entry point's, then the service's) :start-type :account
:dependencies :environment (an alist) :recovery (NIL, or :restart and
:delay-seconds). Signals INVALID-APPLICATION for a service with nothing to run."
  (check-type backend windows-portable-backend)
  (loop for service in (system-services application)
        collect (service-definition service application backend)))

(defun definition-json (definition)
  "DEFINITION as json-protocol writes an object: an alist, which keeps its order.
NIL would be false, so nothing is :null, an empty list a vector and an empty
object a hash table."
  (destructuring-bind (&key name display-name description bin-path arguments
                         start-type account dependencies environment recovery)
      definition
    `(("name" . ,name)
      ("displayName" . ,display-name)
      ("description" . ,(or description :null))
      ("binPath" . ,bin-path)
      ("arguments" . ,(coerce arguments 'vector))
      ("startType" . ,start-type)
      ("account" . ,(or account :null))
      ("dependencies" . ,(coerce dependencies 'vector))
      ("environment" . ,(or environment (make-hash-table :test 'equal)))
      ("recovery" . ,(if recovery
                         `(("restart" . t)
                           ("delaySeconds"
                            . ,(or (getf recovery :delay-seconds) :null)))
                         :null)))))

(defun services-json (application backend)
  "The text of services.json, the array of APPLICATION's SERVICE-DEFINITIONS that
install.ps1 and uninstall.ps1 read, or NIL without services of system scope."
  (let ((definitions (service-definitions application backend)))
    (when definitions
      (format nil "~A~%"
              (json-protocol:encode (map 'vector #'definition-json definitions)
                                    :indent 2 :ensure-ascii t)))))
