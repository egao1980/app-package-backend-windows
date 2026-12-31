(in-package #:app-package-backend-windows)

;;; The subsystem field of a PE image. The DOS header has the offset of the PE
;;; signature at #x3C; a COFF header of 20 octets follows the signature, then the
;;; optional header, with the subsystem at offset 68 for PE32 and PE32+.

(defparameter *pe-subsystems*
  '((1 . :native) (2 . :gui) (3 . :console) (5 . :os2-console)
    (7 . :posix-console) (9 . :windows-ce-gui) (10 . :efi-application)
    (11 . :efi-boot-service-driver) (12 . :efi-runtime-driver) (13 . :efi-rom)
    (14 . :xbox) (16 . :windows-boot-application))
  "The values of the subsystem field that have a name.")

(defun little-endian (octets offset size)
  (loop for i below size
        sum (ash (aref octets (+ offset i)) (* 8 i))))

(defun subsystem-offset (octets)
  "The index of the subsystem field, or NIL when OCTETS is not a PE image."
  (when (and (>= (length octets) #x40)
             (= (little-endian octets 0 2) #x5A4D)) ; MZ
    (let* ((signature (little-endian octets #x3C 4))
           (field (+ signature 4 20 68)))
      (when (and (<= (+ field 2) (length octets))
                 (= (little-endian octets signature 4) #x4550)) ; PE, 0, 0
        field))))

(defun pe-subsystem (octets)
  "The subsystem of the Windows executable in OCTETS: :console, :gui, another
keyword, or the number of a value without a name. NIL when OCTETS is not a PE
image."
  (check-type octets (vector (unsigned-byte 8)))
  (let ((field (subsystem-offset octets)))
    (when field
      (let ((value (little-endian octets field 2)))
        (or (cdr (assoc value *pe-subsystems*)) value)))))

(defun set-pe-subsystem (octets kind)
  "A copy of the Windows executable in OCTETS whose subsystem is KIND, a value
PE-SUBSYSTEM returns. The header's checksum is left as it is: Windows checks it
only for drivers and some system libraries. An error when OCTETS is not a PE
image."
  (check-type octets (vector (unsigned-byte 8)))
  (check-type kind (or keyword (unsigned-byte 16)))
  (let ((value (if (integerp kind)
                   kind
                   (or (car (rassoc kind *pe-subsystems*))
                       (error "~S is not a PE subsystem" kind))))
        (field (or (subsystem-offset octets)
                   (error "Not a PE image (~D octets)" (length octets))))
        (copy (copy-seq octets)))
    (setf (aref copy field) (ldb (byte 8 0) value)
          (aref copy (1+ field)) (ldb (byte 8 8) value))
    copy))
