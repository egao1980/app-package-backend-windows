(in-package #:app-package-backend-windows/tests)

(deftest the-windows-portable-backend
  (let ((backend (amd64)))
    (ok (typep backend 'windows-portable-backend))
    (ok (typep backend 'package-backend))
    (ok (eq :windows-portable (backend-format backend)))
    (ok (eq :windows (backend-os backend)))
    (ok (equal "amd64" (backend-architecture backend)))
    (ok (eq :zip (windows-portable-backend-archive backend))))
  (ok (null (windows-portable-backend-archive (amd64 :archive nil)))))

(deftest what-a-portable-folder-can-express
  (ok (equal '(:console-entry-point :gui-entry-point :icons :desktop-entry
               :url-schemes :autostart :service-system-scope :service-restart
               :service-restart-delay :service-user-account
               :service-environment :service-dependencies :install-hooks)
             (backend-capabilities (amd64))))
  (with-fixture (dir temp-dir)
    (ok (null (unsupported-features (simple-application dir) (amd64))))
    (ok (equal '(:commands-on-path :service-user-scope)
               (mapcar #'unsupported-feature-name
                       (unsupported-features (full-application dir) (amd64)))))))

(deftest role-directories-are-in-the-folder
  (with-fixture (dir temp-dir)
    (let ((app (simple-application dir))
          (backend (amd64)))
      (ok (equal "hello-1.2.3-windows-amd64" (root-directory-name app backend)))
      (loop for (role directory)
              in '((:program "hello-1.2.3-windows-amd64/")
                   (:library "hello-1.2.3-windows-amd64/")
                   (:helper "hello-1.2.3-windows-amd64/")
                   (:resource "hello-1.2.3-windows-amd64/resources/")
                   (:documentation "hello-1.2.3-windows-amd64/doc/")
                   (:license "hello-1.2.3-windows-amd64/licenses/")
                   (:configuration "hello-1.2.3-windows-amd64/config/")
                   (:data "hello-1.2.3-windows-amd64/data/"))
            do (ok (equal directory (role-directory backend app role))
                   (format nil "~(~A~)" role))))))

(deftest the-file-name
  (with-fixture (dir temp-dir)
    (let ((app (simple-application dir)))
      (ok (equal "hello-1.2.3-windows-amd64.zip" (package-file-name app (amd64))))
      (ok (equal "hello-1.2.3-windows-amd64"
                 (package-file-name app (amd64 :archive nil)))
          "without an archive the package is the folder"))))

(deftest portable-executable-images
  (ok (eq :console (pe-subsystem (pe 3))))
  (ok (eq :gui (pe-subsystem (pe 2))))
  (ok (null (pe-subsystem (ascii "#!/bin/sh"))) "not a PE image")
  (ok (null (pe-subsystem (ascii "MZ"))) "too short to be one")
  (let* ((console (pe 3))
         (gui (set-pe-subsystem console :gui)))
    (ok (eq :gui (pe-subsystem gui)))
    (ok (eq :console (pe-subsystem console)) "the argument is not changed")
    (ok (= (length console) (length gui)))
    (ok (= 1 (count nil (map 'list #'= console gui))) "one octet differs")
    (ok (eq :console (pe-subsystem (set-pe-subsystem gui :console)))))
  (ok (signals (set-pe-subsystem (ascii "#!/bin/sh") :gui) 'error)))

(deftest what-a-portable-folder-requires
  (with-fixture (dir temp-dir)
    (ok (null (application-problems (simple-application dir) (amd64))))
    (make-dist dir :program "#!/bin/sh")
    (let* ((app (apply #'make-application
                       (list :name "hello" :version "1.2.3"
                             :payloads (list (make-payload
                                              :source (merge-pathnames "dist/" dir)
                                              :role :program))
                             :entry-points (list (make-entry-point
                                                  :name "hello"
                                                  :executable "hello")))))
           (problems (application-problems app (amd64))))
      (ok (equal '(:not-a-pe-executable) (mapcar #'problem-kind problems)))
      (ok (eq (application-primary-entry-point app)
              (problem-subject (first problems))))
      (ok (signals (validate-application app (amd64)) 'invalid-application)))
    (let* ((app (make-application
                 :name "hello" :version "1.2.3"
                 :payloads (list (make-payload :source "x" :role :program
                                               :destination "other.exe"))
                 :entry-points (list (make-entry-point :name "hello"
                                                       :executable "hello"))))
           (kinds (mapcar #'problem-kind (application-problems app (amd64)))))
      (ok (equal '(:missing-executable) kinds)
          "an executable that is not there is the protocol's problem only"))))
