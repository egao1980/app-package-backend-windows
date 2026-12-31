(in-package #:app-package-backend-windows/tests)

(defun file-paths (tree)
  (sort (loop for entry in (tree-entries tree)
              when (eq :file (tree-entry-type entry))
                collect (tree-entry-path entry))
        #'string<))

(defun u16 (octets offset)
  (+ (aref octets offset) (ash (aref octets (1+ offset)) 8)))

(deftest the-staged-folder
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (backend (amd64))
           (tree (stage-application app backend)))
      (ok (equal '("hello-1.2.3-windows-amd64/app-package.sexp"
                   "hello-1.2.3-windows-amd64/config/app.conf"
                   "hello-1.2.3-windows-amd64/hello.exe"
                   "hello-1.2.3-windows-amd64/hello.ico"
                   "hello-1.2.3-windows-amd64/install.ps1"
                   "hello-1.2.3-windows-amd64/libfoo.dll"
                   "hello-1.2.3-windows-amd64/resources/www/index.html"
                   "hello-1.2.3-windows-amd64/services.json"
                   "hello-1.2.3-windows-amd64/uninstall.ps1")
                 (file-paths tree)))
      (flet ((octets (name)
               (tree-entry-octets
                (tree-entry tree (format nil "hello-1.2.3-windows-amd64/~A" name))))
             (file (name)
               (tree-file-string
                tree (format nil "hello-1.2.3-windows-amd64/~A" name))))
        (ok (eq :gui (pe-subsystem (octets "hello.exe")))
            "a GUI entry point's executable gets the GUI subsystem")
        (ok (eq :console (pe-subsystem (file-octets (merge-pathnames
                                                     "dist/hello.exe" dir))))
            "the source file is not touched")
        (ok (equal (services-json app backend) (file "services.json")))
        (ok (equal (install-script app backend) (file "install.ps1")))
        (ok (equal (uninstall-script app backend) (file "uninstall.ps1")))
        (let ((ico (octets "hello.ico")))
          (ok (eq :ico (image-protocol:sniff-format ico)))
          (ok (= 5 (u16 ico 4))
              "16 24 32 48 64: sizes stop at the largest source"))
        (let ((layout (let ((*read-eval* nil))
                        (read-from-string (file "app-package.sexp")))))
          (ok (eq :windows-portable (getf layout :format)))
          (ok (equal "resources/"
                     (cdr (assoc :resource (getf layout :roles))))))))
    (let ((tree (stage-application (simple-application dir) (amd64))))
      (ok (equal '("hello-1.2.3-windows-amd64/app-package.sexp"
                   "hello-1.2.3-windows-amd64/hello.exe"
                   "hello-1.2.3-windows-amd64/libfoo.dll")
                 (file-paths tree))
          "a plain program has nothing else")
      (ok (eq :console
              (pe-subsystem
               (tree-entry-octets
                (tree-entry tree "hello-1.2.3-windows-amd64/hello.exe"))))
          "a console entry point stays a console program"))))

(deftest a-program-made-by-cl-repo-bundle
  (with-fixture (dir temp-dir)
    (flet ((app (kind bundled)
             (prog1 (simple-application
                     dir :entry-points (list (make-entry-point :name "hello"
                                                               :executable "hello"
                                                               :kind kind)))
               ;; What cl-repo bundle writes: a program of that kind, and the manifest.
               (write-file dir "dist/hello.exe" (pe (ecase bundled (:gui 2) (:console 3))))
               (write-file dir "dist/bundle.sexp" (manifest-text bundled))))
           (staged (app)
             (tree-entry-octets
              (tree-entry (stage-application app (amd64))
                          "hello-1.2.3-windows-amd64/hello.exe")))
           (source ()
             (file-octets (merge-pathnames "dist/hello.exe" dir))))
      (let ((app (app :gui :gui)))
        (ok (null (application-problems app (amd64))))
        (ok (eq :gui (pe-subsystem (staged app))))
        (ok (equalp (source) (staged app)) "packaged as it is"))
      (let ((app (app :console :console)))
        (ok (null (application-problems app (amd64))))
        (ok (equalp (source) (staged app))))
      (let* ((app (app :gui :console))
             (problems (application-problems app (amd64))))
        (ok (equal '(:console-bundle) (mapcar #'problem-kind problems))
            "a console program for a GUI entry point is refused")
        (ok (eq (application-primary-entry-point app)
                (problem-subject (first problems))))
        (ok (search "--gui" (problem-message (first problems)))
            "the message says how to build it")
        (ok (signals (validate-application app (amd64)) 'invalid-application))
        (ok (equalp (source) (staged app))
            "who goes on all the same gets the program as it was built")))))

(defun members (archive)
  (mapcar #'compression-protocol:archive-entry-name
          (compression-protocol:archive-entries archive)))

(deftest the-zip
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (backend (amd64))
           (result (quietly
                     (build-package app backend
                                    :output-directory (merge-pathnames "out/" dir))))
           (path (package-result-path result))
           (zip (compression-protocol:open-archive (file-octets path) :format :zip))
           (names (members zip)))
      (ok (equal "hello-1.2.3-windows-amd64.zip" (file-namestring path)))
      (ok (eq :windows-portable (package-result-format result)))
      (ok (= 64 (length (package-result-checksum result))))
      (ok (every (lambda (name) (eql 0 (search "hello-1.2.3-windows-amd64/" name)))
                 names)
          "everything is in one folder")
      (ok (member "hello-1.2.3-windows-amd64/hello.exe" names :test #'equal))
      (ok (member "hello-1.2.3-windows-amd64/resources/www/index.html" names
                  :test #'equal))
      (ok (eq :gui (pe-subsystem
                    (compression-protocol:read-entry
                     zip "hello-1.2.3-windows-amd64/hello.exe"))))
      (ok (equal (services-json app backend)
                 (text (compression-protocol:read-entry
                        zip "hello-1.2.3-windows-amd64/services.json")))))))

(deftest the-folder
  (with-fixture (dir temp-dir)
    (let* ((app (simple-application dir))
           (result (build-package app (amd64 :archive nil)
                                  :output-directory (merge-pathnames "out/" dir)))
           (path (package-result-path result)))
      (ok (uiop:directory-pathname-p path))
      (ok (equal "hello-1.2.3-windows-amd64"
                 (first (last (pathname-directory path)))))
      (ok (equalp (pe 3) (file-octets (merge-pathnames "hello.exe" path))))
      (ok (uiop:file-exists-p (merge-pathnames "app-package.sexp" path)))
      (ok (null (package-result-checksum result)) "a directory has no checksum")
      (ok (signals (build-package app (amd64 :archive nil)
                                  :output-directory (merge-pathnames "out/" dir))
                   'package-exists)
          "an existing folder is not replaced silently"))))

(deftest building-is-repeatable
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (one (quietly (build-package
                          app (amd64)
                          :output-directory (merge-pathnames "one/" dir))))
           (two (quietly (build-package
                          app (amd64)
                          :output-directory (merge-pathnames "two/" dir)))))
      (ok (equal (package-result-checksum one) (package-result-checksum two))
          "the same description gives the same bytes"))))

(deftest signing-is-a-warning-for-now
  (with-fixture (dir temp-dir)
    (let* ((warned '())
           (app (simple-application
                 dir :signing (make-signing
                               :identity (stack-secrets:make-secret-ref
                                          :name "authenticode" :key "pfx"))))
           (result (handler-bind ((unsupported-feature
                                    (lambda (c)
                                      (push (unsupported-feature-name c) warned)
                                      (muffle-warning c))))
                     (build-package app (amd64) :output-directory dir))))
      (ok (equal '(:signing) warned))
      (ok (uiop:file-exists-p (package-result-path result))))))
