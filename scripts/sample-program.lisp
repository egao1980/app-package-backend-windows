;;;; Saves a small executable for the CI check of a package: with a file
;;;; name as its first argument it writes its arguments there and exits;
;;;; with --serve (then an optional file name) it does the same and stays.
;;;;
;;;;   sbcl --non-interactive --load scripts/sample-program.lisp <output file>

(defun sample-main ()
  (let* ((arguments (rest sb-ext:*posix-argv*))
         (serve (equal "--serve" (first arguments)))
         (file (if serve (second arguments) (first arguments))))
    (when file
      (with-open-file (out file :direction :output :if-exists :supersede)
        (format out "apkg-sample started:~{ ~A~}~%" arguments)))
    (when serve
      (loop (sleep 5)))
    (sb-ext:exit :code 0 :abort t)))

(let ((output (first (last sb-ext:*posix-argv*))))
  (ensure-directories-exist output)
  (sb-ext:save-lisp-and-die output :executable t :toplevel #'sample-main
                                   :save-runtime-options t))
