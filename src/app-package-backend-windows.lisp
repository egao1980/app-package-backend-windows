(in-package #:app-package-backend-windows)

(defun greet (name)
  "A greeting for NAME."
  (check-type name string)
  (format nil "Hello, ~a!" name))
