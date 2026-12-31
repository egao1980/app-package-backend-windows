(in-package #:app-package-backend-windows)

;;; The files of the folder that are not payloads.

(defun stage-gui-executables (tree application backend)
  "Give the staged executable of each :gui entry point the GUI subsystem, so that
Windows opens no console for it. A file that is not a PE image is left alone: it
is one of APPLICATION-PROBLEMS, and who gets here chose to go on."
  (dolist (entry-point (application-entry-points application))
    (when (eq (entry-point-kind entry-point) :gui)
      (let* ((entry (staged-executable tree entry-point application backend))
             (octets (and entry (tree-entry-octets entry))))
        (unless (member (and octets (pe-subsystem octets)) '(nil :gui))
          (handler-bind ((duplicate-tree-path #'continue)) ; replace the file
            (tree-add-file tree (tree-entry-path entry)
                           (set-pe-subsystem octets :gui)
                           :mode (tree-entry-mode entry))))))))

(defun ico-octets (icons)
  "An .ico with the sizes Windows uses, up to the largest source of ICONS."
  (image-protocol:encode-image
   (image-protocol:icon-images
    (icon-image icons (icon-set-largest-size icons)) :ico)
   :ico))

(defmethod stage-application (application (backend windows-portable-backend))
  (let ((tree (stage-payloads application backend))
        (icons (application-icons application)))
    (stage-gui-executables tree application backend)
    (flet ((add (name content)
             (when content
               (tree-add-file tree (in-root application backend name) content))))
      (add (icon-file-name application) (and icons (ico-octets icons)))
      (add "services.json" (services-json application backend))
      (add "install.ps1" (install-script application backend))
      (add "uninstall.ps1" (uninstall-script application backend)))
    tree))
