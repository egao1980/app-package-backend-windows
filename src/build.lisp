(in-package #:app-package-backend-windows)

(defun zip-octets (tree)
  "A zip of TREE, directories included. A zip entry has no Unix mode. The writer's
default date is fixed, so the same tree gives the same bytes."
  (compression-protocol:write-archive-bytes
   (loop for (name octets) in (tree-archive-entries tree :directories t)
         collect (list name octets))
   :format :zip :method :deflate))

;; The protocol's :around method has validated APPLICATION, made OUTPUT-DIRECTORY
;; and refused to replace an existing file or folder.
(defmethod build-package (application (backend windows-portable-backend)
                          &key output-directory overwrite)
  (declare (ignore overwrite))
  (let ((tree (stage-application application backend))
        (path (merge-pathnames (uiop:parse-native-namestring
                                (package-file-name application backend))
                               output-directory)))
    (cond ((windows-portable-backend-archive backend)
           (let ((octets (zip-octets tree)))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :element-type '(unsigned-byte 8))
               (write-sequence octets out))))
          (t
           (write-tree tree output-directory)
           (setf path (uiop:ensure-directory-pathname path))))
    (make-package-result :path path :application application
                         :backend backend :tree tree)))
