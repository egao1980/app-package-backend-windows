(defsystem "app-package-backend-windows"
  :version "0.1.0"
  :description "app-package-protocol backend: Windows portable folders and zips with .ico, GUI subsystem and a Windows service definition"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ()
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "app-package-backend-windows"))
  :in-order-to ((test-op (test-op "app-package-backend-windows/tests"))))

(defsystem "app-package-backend-windows/tests"
  :depends-on ("app-package-backend-windows" "rove")
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "main"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "Tests failed: ~A" (component-name c)))))
