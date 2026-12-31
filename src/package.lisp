(defpackage #:app-package-backend-windows
  (:use #:cl #:app-package-protocol)
  (:export #:windows-portable-backend #:make-windows-portable-backend
           #:windows-portable-backend-archive
           #:root-directory-name
           ;; PE images
           #:pe-subsystem #:set-pe-subsystem
           ;; the generated files, as data and as strings
           #:service-definitions #:services-json
           #:install-script #:uninstall-script))
