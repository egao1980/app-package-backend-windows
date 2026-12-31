(defsystem "app-package-backend-windows"
  :version "0.2.0"
  :description "app-package-protocol backend: Windows portable folder or zip with .ico, install scripts and service definitions"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "app-package-protocol" "0.2.0")
               (:version "compression-protocol" "0.17.0")
               (:version "image-protocol" "0.5.0")
               (:version "json-protocol" "0.22.0"))
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "pe")
               (:file "backend")
               (:file "services")
               (:file "scripts")
               (:file "stage")
               (:file "build"))
  :in-order-to ((test-op (test-op "app-package-backend-windows/tests"))))

(defsystem "app-package-backend-windows/tests"
  :depends-on ("app-package-backend-windows"
               "compression-backend-chipz"
               (:version "image-backend-lisp" "0.2.0")
               "json-backend-jzon"
               (:version "rove" "0.15.1")
               (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "backend-test")
               (:file "text-test")
               (:file "package-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "Tests failed: ~A" (component-name c)))))
