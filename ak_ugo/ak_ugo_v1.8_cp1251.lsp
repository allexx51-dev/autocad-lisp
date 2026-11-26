;;; ============================================================
;;; ak_ugo.lsp  v1.8  —  расстановка УГО электроустановочных изделий на плане
;;; AutoCAD / AutoCAD Electrical 2021
;;;
;;; Команды:
;;;   AKUGO  — окно: список механизмов с превью УГО, параметры, «Поставить»
;;;   AKUR   — повторить последний механизм без окна
;;;   AKHGT  — высоты установки: выноска со стрелкой / показать / скрыть / задать
;;;   AKFRAME — рамки: авто по соседству / объединить / разбить / тип
;;;   AKCOUNT — подсчёт механизмов и рамок: командная строка, CSV, таблица
;;;
;;; v1.2: заливки — SOLID (HATCH в блоке не создавался); высота хранится
;;;   в невидимом атрибуте H, на чертёж выводится только командой AKHGT.
;;; v1.3: стыковка соседних УГО краями вдоль стены; слои 1-приборы свет / 2-приборы сила /
;;;   3-приборы UTP / 4-приборы термо.
;;; v1.8: образец выноски (MATCHPROP), высота принимается щелчком, масштаб УГО на весь чертёж.
;;; v1.7.1: исправлен ключ рамки выноски (стрелка уходила в общий центр); полка у текста.
;;; v1.7: выноска высоты — одна на рамку, стрелка в середину кромки рамки; размеры из стиля.
;;; v1.6: высота выноской (MLEADER) — AKHGT, вариант по умолчанию.
;;; v1.5: галочка «Показать рамки» — обводы рамок на плане (слой 5-рамки).
;;; v1.4: щит (накладной/встраиваемый, ширина, глубина, по центру/от края); рамки; подсчёт.
;;;
;;; v1.1: библиотека — УГО пользователя из его DXF (21.11.2026), натуральный
;;;   размер: купол диаметром 72 = шаг рамки. Масштаб УГО — множитель (1 = 1:1, 2 = 2:1).
;;;   Слой по типу механизма (слои пользователя). Многоместные розетки:
;;;   N куполов с шагом 72. Заливки — HATCH SOLID.
;;;
;;; Логика «к стене»:
;;;   щелчок рядом с гранью стены (LINE / LWPOLYLINE / POLYLINE / ARC / CIRCLE)
;;;   -> ближайшая грань в радиусе захвата -> точка на грани
;;;   -> блок разворачивается так, что его +Y смотрит в помещение (в сторону щелчка).
;;;   Щелчок точно в грань (привязкой) -> программа спросит сторону помещения.
;;;
;;; Блоки: AKU_<код> (многоместные AKU_<код>_<N>). Если блок с таким именем уже
;;;   есть в чертеже и НЕ создан этой программой — вставляется он, без изменений.
;;;   Начало блока — середина основания на грани стены, +Y — в помещение.
;;; ============================================================

(vl-load-com)
(setq *aku:ver* "1.8")
(setq *aku:hw* nil)   ; сброс кеша габаритов при загрузке
(setq *aku:step* 72.0)   ; шаг мест многоместной розетки = ширина купола = шаг рамки

;;; ---------- библиотека ----------
;;; (код "Наименование" к_стене высота_по_умолч "метка" (примитивы) многоместн "слой" цвет_слоя)
;;; Примитивы, мм (1:1), начало — середина основания на стене, +Y в помещение:
;;;   (L x1 y1 x2 y2)              отрезок
;;;   (A cx cy r a1 a2)            дуга, градусы против часовой
;;;   (C cx cy r)                  окружность
;;;   (P (x y bulge) (x y bulge)…) залитый замкнутый контур (HATCH SOLID)
;;;   (H x y)                      место подписи высоты (иначе — справа от УГО)
;;;   также S / F / Q / R / K / N из v1.0
(setq *aku:lib*
 '(
  ("VK1" "1-клавишный выключатель" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90))
     nil "1-приборы свет" 5)
  ("VK2" "2-клавишный выключатель" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (L 0 55.75 30.5 55.75))
     nil "1-приборы свет" 5)
  ("VK3" "3-клавишный выключатель" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (L 0 60.24 30.5 60.24)
     (L 0 44.98 30.5 44.98))
     nil "1-приборы свет" 5)
  ("VP1" "1-клавишный переключатель" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (P (0 0 0) (0 36 0.41) (-36 0 0))
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (L 0 36 0 0))
     nil "1-приборы свет" 5)
  ("VP2" "2-клавишный переключатель" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (P (0 0 0) (0 36 0.41) (-36 0 0))
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (L 0 36 0 0)
     (L 0 55.75 30.5 55.75))
     nil "1-приборы свет" 5)
  ("VX1" "1-клавишный крестовый" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (P (-36 0 -0.41) (0 36 -0.41) (36 0 0))
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90))
     nil "1-приборы свет" 5)
  ("VX2" "2-клавишный крестовый" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (P (36 0 0.41) (0 36 0.41) (-36 0 0))
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (L 0 55.75 30.5 55.75))
     nil "1-приборы свет" 5)
  ("DIM" "Диммер" T "900" ""
     ((L 0 45.88 0 75.5)
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (P (30.5 55.75 0) (-30.5 36 0) (0 36 0) (30.5 36 0))
     (L 0 36 30.5 36)
     (L 0 36 -30.5 36)
     (L 30.5 36 30.5 55.75)
     (L 30.5 55.75 -30.5 36))
     nil "1-приборы свет" 5)
  ("KN1" "1-клавишная кнопка" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (L 0 75.5 -30.5 75.5))
     nil "1-приборы свет" 5)
  ("KN2" "2-клавишная кнопка" T "900" ""
     ((L 0 36 0 75.5)
     (L 0 75.5 30.5 75.5)
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90)
     (L 0 75.5 -30.5 75.5)
     (L 0 55.75 30.5 55.75)
     (L 0 55.75 -30.5 55.75))
     nil "1-приборы свет" 5)
  ("SV" "Светильник" nil "" ""
     ((C 0 0 50)
     (L 35.36 -35.36 -35.36 35.36)
     (L -35.36 -35.36 35.36 35.36))
     nil "1-приборы свет" 5)
  ("VYO" "Вывод кабеля освещения из конструкций" T "" ""
     ((P (36 0 0) (-36 0 1))
     (L -36 0 36 0)
     (C 0 0 36))
     nil "1-приборы свет" 5)
  ("VKO" "Вывод кабеля освещения из коробки" T "" ""
     ((L 0 36 0 75.5)
     (A 0 0 36 90 180)
     (L -36 0 36 0)
     (A 0 0 36 0 90))
     nil "1-приборы свет" 5)
  ("ROZ" "Розетка L-N-PE" T "300" ""
     ((A 0 0 36 0 180)
     (L -36 0 36 0)
     (L 0 36 0 72)
     (L -36 36 36 36))
     T "2-приборы сила" 1)
  ("ROZN" "Розетка накладная L-N-PE" T "300" ""
     ((A 0 40 36 0 180)
     (L -36 40 36 40)
     (L 0 76 0 112)
     (L -36 76 36 76)
     (L -36 40 -36 0)
     (L -36 0 36 0)
     (L 36 0 36 40))
     T "2-приборы сила" 1)
  ("ROZW" "Розетка IP44 L-N-PE" T "300" ""
     ((P (36 0 1) (-36 0 0))
     (A 0 0 36 0 180)
     (L -36 0 36 0)
     (L 0 36 0 72)
     (L -36 36 36 36))
     T "2-приборы сила" 1)
  ("ROZWN" "Розетка накладная IP44 L-N-PE" T "300" ""
     ((L -36 40 -36 0)
     (L -36 0 36 0)
     (L 36 0 36 40)
     (P (36 40 1) (-36 40 0))
     (A 0 40 36 0 180)
     (L -36 40 36 40)
     (L 0 76 0 112)
     (L -36 76 36 76))
     T "2-приборы сила" 1)
  ("ROZ3" "Розетка 3L-N-PE" T "300" ""
     ((A 0 0 36 0 180)
     (L -36 0 36 0)
     (L 0 36 0 72)
     (L -36 36 36 36)
     (L 0 36 -23.96 59.96)
     (L 0 36 23.96 59.96))
     T "2-приборы сила" 1)
  ("VYS" "Вывод силового кабеля из конструкций" T "" ""
     ((P (-26.52 0 1) (26.52 0 1))
     (C 0 0 26.52))
     nil "2-приборы сила" 1)
  ("VKS" "Вывод силового кабеля из коробки" T "" ""
     ((A 0 0 36 0 180)
     (L -36 0 36 0)
     (L 0 36 0 72))
     nil "2-приборы сила" 1)
  ("UTPV" "Кабельвывод UTP" T "300" ""
     ((P (0 101.82 0) (0 0 0) (50.91 50.91 0))
     (L 0 0 50.91 50.91)
     (L 50.91 50.91 0 101.82)
     (L 0 101.82 -50.91 50.91)
     (L -50.91 50.91 0 0)
     (L 0 0 0 101.82))
     nil "3-приборы UTP" 6)
  ("UTP1" "Розетка одинарная UTP" T "300" ""
     ((P (-25.46 25.46 0) (0 0 0) (25.46 25.46 0.41))
     (A 0 0 36 0 180)
     (L -36 0 36 0)
     (L 0 36 0 72)
     (L 0 0 -25.46 25.46)
     (L 0 0 25.46 25.46))
     T "3-приборы UTP" 6)
  ("UTP2" "Розетка двойная UTP" T "300" ""
     ((P (-25.46 25.46 0) (0 0 0) (25.46 25.46 0.41))
     (A 0 0 36 0 180)
     (L -36 0 36 0)
     (L 0 0 -25.46 25.46)
     (L 0 0 25.46 25.46)
     (L -25.46 25.46 -25.46 72)
     (L 25.46 72 25.46 25.46))
     T "3-приборы UTP" 6)
  ("KR" "Коробка распределительная" T "" ""
     ((L -50 100 50 100)
     (L 50 100 50 0)
     (L 50 0 -50 0)
     (L -50 0 -50 100))
     nil "2-приборы сила" 1)
  ("KRW" "Коробка распределительная IP44" T "" ""
     ((P (50 100 0) (-50 100 0) (-50 0 0) (50 0 0))
     (L -50 100 50 100)
     (L 50 100 50 0)
     (L 50 0 -50 0)
     (L -50 0 -50 100))
     nil "2-приборы сила" 1)
  ("TPN" "Термостат накладной" T "900" ""
     ((L -50 0 50 0)
     (L 50 0 50 100)
     (L 50 100 -50 100)
     (L -50 100 -50 0)
     (P (0 86 0) (-36 14 0) (36 14 0))
     (L 36 14 -36 14)
     (L -36 14 -36 86)
     (L -36 86 36 86)
     (L 36 86 36 14)
     (L 36 14 0 86)
     (L 0 86 -36 14))
     nil "4-приборы термо" 3)
  ("TPV" "Термостат встраиваемый" T "900" ""
     ((P (0 72 0) (-36 0 0) (36 0 0))
     (L 36 0 -36 0)
     (L -36 0 -36 72)
     (L -36 72 36 72)
     (L 36 72 36 0)
     (L 36 0 0 72)
     (L 0 72 -36 0))
     nil "4-приборы термо" 3)
 ))

;;; ---------- утилиты ----------
(defun aku:doc () (vla-get-activedocument (vlax-get-acad-object)))
(defun aku:blocks () (vla-get-blocks (aku:doc)))
(defun aku:d2r (a) (* pi (/ a 180.0)))
(defun aku:tan (a) (/ (sin a) (cos a)))
(defun aku:pol (a r) (list (* r (cos (aku:d2r a))) (* r (sin (aku:d2r a)))))
(defun aku:w (p) (trans p 1 0))
(defun aku:ucsang () (angle '(0 0 0) (trans '(1 0 0) 1 0 T)))
(defun aku:norm (a)
  (while (< a 0.0) (setq a (+ a pi pi)))
  (while (>= a (+ pi pi)) (setq a (- a pi pi)))
  a
)
(defun aku:multi-p (it) (nth 6 it))
(defun aku:places (it) (if (aku:multi-p it) (max 1 (atoi *aku:mst*)) 1))
(defun aku:bname (it / n)
  (setq n (aku:places it))
  (strcat "AKU_" (car it) (if (> n 1) (strcat "_" (itoa n)) ""))
)
(defun aku:env (k d / v) (if (setq v (getenv (strcat "AKUGO_" k))) v d))
(defun aku:putenv (k v) (setenv (strcat "AKUGO_" k) v))

;;; ---------- настройки ----------
(defun aku:load-settings ()
  (if (not *aku:scf*) (setq *aku:scf* (aku:env "SCF" "1")))
  (if (not *aku:ofs*) (setq *aku:ofs* (aku:env "OFS" "0")))
  (if (not *aku:hgt*) (setq *aku:hgt* (aku:env "HGT" "300")))
  (if (not *aku:lbl*) (setq *aku:lbl* (aku:env "LBL" "1")))
  (if (not *aku:txt*) (setq *aku:txt* (aku:env "TXT" "100")))
  (if (not *aku:mst*) (setq *aku:mst* (aku:env "MST" "1")))
  (if (not *aku:cap*) (setq *aku:cap* (aku:env "CAP" "400")))
  (if (not *aku:wal*) (setq *aku:wal* (aku:env "WAL" "1")))
  (if (not *aku:wly*) (setq *aku:wly* (aku:env "WLY" "*")))
  (if (not *aku:snp*) (setq *aku:snp* (aku:env "SNP" "1")))
  (if (not *aku:frs*) (setq *aku:frs* (aku:env "FRS" "0")))
  (if (not *aku:shk*) (setq *aku:shk* (aku:env "SHK" "0")))
  (if (not *aku:shi*) (setq *aku:shi* (aku:env "SHI" "0")))
  (if (not *aku:shw*) (setq *aku:shw* (aku:env "SHW" "400")))
  (if (not *aku:shd*) (setq *aku:shd* (aku:env "SHD" "120")))
  (if (not *aku:shh*) (setq *aku:shh* (aku:env "SHH" "1600")))
  (if (not *aku:idx*) (setq *aku:idx* (atoi (aku:env "IDX" "0"))))
  (if (or (< *aku:idx* 0) (>= *aku:idx* (length *aku:lib*))) (setq *aku:idx* 0))
)
(defun aku:save-settings ()
  (aku:putenv "SCF" *aku:scf*) (aku:putenv "OFS" *aku:ofs*)
  (aku:putenv "HGT" *aku:hgt*) (aku:putenv "LBL" *aku:lbl*)
  (aku:putenv "TXT" *aku:txt*) (aku:putenv "MST" *aku:mst*)
  (aku:putenv "CAP" *aku:cap*) (aku:putenv "WAL" *aku:wal*)
  (aku:putenv "WLY" *aku:wly*) (aku:putenv "SNP" *aku:snp*)
  (aku:putenv "FRS" *aku:frs*) (aku:putenv "SHK" *aku:shk*) (aku:putenv "SHI" *aku:shi*) (aku:putenv "SHW" *aku:shw*)
  (aku:putenv "SHD" *aku:shd*) (aku:putenv "SHH" *aku:shh*) (aku:putenv "IDX" (itoa *aku:idx*))
)

;;; ---------- разворот составных примитивов ----------
(defun aku:expand1 (prims / out p a r1 r2 t1 e v)
  (foreach p prims
    (if (eq (car p) 'P)
      (setq out (cons (cons 'P (mapcar '(lambda (q) (mapcar 'float q)) (cdr p))) out))
      (progn
        (setq p (cons (car p) (mapcar 'float (cdr p))) v (cdr p))
        (cond
          ((eq (car p) 'R)
           (setq out (cons (append '(L) (aku:pol (nth 0 v) (nth 1 v)) (aku:pol (nth 0 v) (nth 2 v))) out)))
          ((eq (car p) 'K)
           (setq a (nth 0 v) r1 (nth 1 v) r2 (nth 2 v) t1 (nth 3 v) e (aku:pol a r2))
           (setq out (cons (append '(L) (aku:pol a r1) e) out))
           (setq out (cons (append '(L) e (mapcar '+ e (aku:pol (- a 90.0) t1))) out)))
          ((eq (car p) 'Q)
           (setq out (cons (list 'L (nth 0 v) (nth 1 v) (nth 2 v) (nth 1 v)) out)
                 out (cons (list 'L (nth 2 v) (nth 1 v) (nth 2 v) (nth 3 v)) out)
                 out (cons (list 'L (nth 2 v) (nth 3 v) (nth 0 v) (nth 3 v)) out)
                 out (cons (list 'L (nth 0 v) (nth 3 v) (nth 0 v) (nth 1 v)) out)))
          (T (setq out (cons p out)))
        )
      )
    )
  )
  (reverse out)
)

;; сдвиг базового примитива по X
(defun aku:shift (p dx / k v)
  (setq k (car p) v (cdr p))
  (cond
    ((eq k 'P) (cons 'P (mapcar '(lambda (q) (list (+ (car q) dx) (cadr q) (caddr q))) v)))
    ((eq k 'L) (list 'L (+ (nth 0 v) dx) (nth 1 v) (+ (nth 2 v) dx) (nth 3 v)))
    ((eq k 'F) (list 'F (+ (nth 0 v) dx) (nth 1 v) (+ (nth 2 v) dx) (nth 3 v) (+ (nth 4 v) dx) (nth 5 v)))
    ((eq k 'H) nil)   ; подпись высоты одна на блок
    (T (cons k (cons (+ (car v) dx) (cdr v))))   ; A C S N: первая координата — X центра
  )
)

;; базовые примитивы с учётом числа мест n
;;; ---------- щит ----------
(defun aku:panel-p (it) (wcmatch (car it) "SH[NV]_*"))

;; элемент библиотеки для щита по текущим параметрам окна
(defun aku:panel-item ( / w d k code nm h2 pr)
  (setq w (distof *aku:shw*) d (distof *aku:shd*) k *aku:shk*
        code (strcat (if (= k "1") "SHV_" "SHN_") *aku:shw* "x" *aku:shd*)
        nm   (strcat (if (= k "1") "Щит встраиваемый " "Щит накладной ") *aku:shw* "x" *aku:shd*)
        h2 (/ w 2.0))
  (setq pr
    (if (= k "1")
      ;; встраиваемый: половина глубины в стене (контур), половина в помещении (заливка)
      (list (list 'L (- h2) (- (/ d 2.0)) h2 (- (/ d 2.0))) (list 'L h2 (- (/ d 2.0)) h2 (/ d 2.0))
            (list 'L h2 (/ d 2.0) (- h2) (/ d 2.0)) (list 'L (- h2) (/ d 2.0) (- h2) (- (/ d 2.0)))
            (list 'P (list (- h2) 0.0 0.0) (list h2 0.0 0.0) (list h2 (/ d 2.0) 0.0) (list (- h2) (/ d 2.0) 0.0)))
      ;; накладной: на грани стены; у стены контур, в помещении заливка
      (list (list 'L (- h2) 0.0 h2 0.0) (list 'L h2 0.0 h2 d) (list 'L h2 d (- h2) d) (list 'L (- h2) d (- h2) 0.0)
            (list 'P (list (- h2) (/ d 2.0) 0.0) (list h2 (/ d 2.0) 0.0) (list h2 d 0.0) (list (- h2) d 0.0)))))
  (list code nm T *aku:shh* "" pr nil "2-приборы сила" 1)
)

(defun aku:expand (it n / bs out i dx)
  (setq bs (aku:expand1 (nth 5 it)))
  (if (<= n 1)
    bs
    (progn
      (setq i 0)
      (repeat n
        (setq dx (* *aku:step* (- i (/ (- n 1) 2.0))) i (1+ i))
        (foreach p bs (if (setq p (aku:shift p dx)) (setq out (cons p out))))
      )
      (reverse out)
    )
  )
)

(defun aku:arcpts (cx cy r a1 a2 / n i l a sw)
  (setq sw (- a2 a1))
  (if (<= sw 0.0) (setq sw (+ sw 360.0)))
  (setq n (max 4 (fix (/ sw 10.0))) i 0)
  (repeat (1+ n)
    (setq a (aku:d2r (+ a1 (* i (/ sw n))))
          l (cons (list (+ cx (* r (cos a))) (+ cy (* r (sin a)))) l)
          i (1+ i))
  )
  (reverse l)
)

;; точки замкнутого контура с выпуклостями (bulge) -> список (x y), дуги ломаной
(defun aku:bpts (vs / out i v nx b p1 p2 th c rr a0 cen k ns)
  (setq i 0)
  (repeat (length vs)
    (setq v (nth i vs) nx (nth (rem (1+ i) (length vs)) vs) b (caddr v)
          p1 (list (car v) (cadr v)) p2 (list (car nx) (cadr nx))
          out (cons p1 out))
    (if (and (/= b 0.0) (> (setq c (distance p1 p2)) 1e-9))
      (progn
        (setq th (* 4.0 (atan b))
              rr (/ c (* 2.0 (sin (/ th 2.0))))
              cen (polar p1 (+ (angle p1 p2) (- (/ pi 2.0) (/ th 2.0))) rr)
              a0 (angle cen p1)
              ns (max 2 (fix (/ (abs th) (aku:d2r 5.0))))
              k 1)
        (repeat (1- ns)
          (setq out (cons (polar cen (+ a0 (* th (/ k (float ns)))) (abs rr)) out) k (1+ k)))
      )
    )
    (setq i (1+ i))
  )
  (reverse out)
)

;;; ---------- создание блока ----------
(defun aku:style ()
  (if (not (tblsearch "STYLE" "AK_ISOCPEUR"))
    (entmake '((0 . "STYLE") (100 . "AcDbSymbolTableRecord") (100 . "AcDbTextStyleTableRecord")
               (2 . "AK_ISOCPEUR") (70 . 0) (40 . 0.0) (41 . 1.0) (50 . 0.0) (71 . 0)
               (42 . 2.5) (3 . "isocpeur.ttf") (4 . "")))
  )
  "AK_ISOCPEUR"
)

(defun aku:em (l)
  (entmake (append (list (car l)) '((8 . "0") (62 . 0) (370 . -2)) (cdr l)))
)

(defun aku:mksector (cx cy r a1 a2 / rr am b)
  (setq rr (/ r 2.0) am (/ (+ a1 a2) 2.0) b (aku:tan (aku:d2r (/ (- a2 a1) 8.0))))
  (entmake
    (list '(0 . "LWPOLYLINE") '(100 . "AcDbEntity") '(8 . "0") '(62 . 0) '(370 . -2)
          '(100 . "AcDbPolyline") '(90 . 3) '(70 . 0) (cons 43 r)
          (list 10 (+ cx (* rr (cos (aku:d2r a1)))) (+ cy (* rr (sin (aku:d2r a1))))) (cons 42 b)
          (list 10 (+ cx (* rr (cos (aku:d2r am)))) (+ cy (* rr (sin (aku:d2r am))))) (cons 42 b)
          (list 10 (+ cx (* rr (cos (aku:d2r a2)))) (+ cy (* rr (sin (aku:d2r a2))))) '(42 . 0.0)))
)

;; залитый выпуклый контур: веер SOLID-треугольников из центра тяжести вершин
;; (HATCH через entmake внутри определения блока не создаётся — v1.1, проверено пользователем)
(defun aku:mkfill (vs / pts c)
  (setq pts (aku:bpts vs)
        c (list (/ (apply '+ (mapcar 'car pts)) (length pts))
                (/ (apply '+ (mapcar 'cadr pts)) (length pts))))
  (mapcar '(lambda (a b)
             (aku:em (list '(0 . "SOLID") (list 10 (car c) (cadr c) 0.0)
                           (list 11 (car a) (cadr a) 0.0) (list 12 (car b) (cadr b) 0.0)
                           (list 13 (car b) (cadr b) 0.0))))
          pts (append (cdr pts) (list (car pts))))
)

(defun aku:mkatt (x y tag prm def sty ht fl)
  ;; середина-влево (72=0, 74=2); fl: 8 — постоянный, 9 — постоянный + невидимый
  (entmake
    (list '(0 . "ATTDEF") '(8 . "0") '(62 . 0) (cons 7 sty)
          (list 10 x y 0.0) (cons 40 ht) (cons 1 def) (cons 3 prm) (cons 2 tag)
          (cons 70 fl) '(72 . 0) (list 11 x y 0.0) '(74 . 2)))
)

(defun aku:mkprim (p it sty / k v)
  (setq k (car p) v (cdr p))
  (cond
    ((eq k 'L)
     (aku:em (list '(0 . "LINE") (list 10 (nth 0 v) (nth 1 v) 0.0) (list 11 (nth 2 v) (nth 3 v) 0.0))))
    ((eq k 'A)
     (aku:em (list '(0 . "ARC") (list 10 (nth 0 v) (nth 1 v) 0.0) (cons 40 (nth 2 v))
                   (cons 50 (aku:d2r (nth 3 v))) (cons 51 (aku:d2r (nth 4 v))))))
    ((eq k 'C)
     (aku:em (list '(0 . "CIRCLE") (list 10 (nth 0 v) (nth 1 v) 0.0) (cons 40 (nth 2 v)))))
    ((eq k 'P) (aku:mkfill v))
    ((eq k 'S) (aku:mksector (nth 0 v) (nth 1 v) (nth 2 v) (nth 3 v) (nth 4 v)))
    ((eq k 'F)
     (aku:em (list '(0 . "SOLID")
                   (list 10 (nth 0 v) (nth 1 v) 0.0) (list 11 (nth 2 v) (nth 3 v) 0.0)
                   (list 12 (nth 4 v) (nth 5 v) 0.0) (list 13 (nth 4 v) (nth 5 v) 0.0))))
    ((eq k 'N)
     (if (/= (nth 4 it) "") (aku:mkatt (nth 0 v) (nth 1 v) "LBL" "Метка" (nth 4 it) sty 2.0 8)))
  )
)

;; все точки примитивов (для габарита)
(defun aku:pts (bs / l v)
  (foreach p bs
    (setq v (cdr p))
    (cond
      ((eq (car p) 'L) (setq l (append (list (list (nth 0 v) (nth 1 v)) (list (nth 2 v) (nth 3 v))) l)))
      ((eq (car p) 'A) (setq l (append (aku:arcpts (nth 0 v) (nth 1 v) (nth 2 v) (nth 3 v) (nth 4 v)) l)))
      ((eq (car p) 'C) (setq l (append (aku:arcpts (nth 0 v) (nth 1 v) (nth 2 v) 0.0 360.0) l)))
      ((eq (car p) 'S) (setq l (append (aku:arcpts (nth 0 v) (nth 1 v) (nth 2 v) (nth 3 v) (nth 4 v)) l)))
      ((eq (car p) 'P) (setq l (append (aku:bpts v) l)))
      ((eq (car p) 'F) (setq l (append (list (list (nth 0 v) (nth 1 v)) (list (nth 2 v) (nth 3 v))
                                             (list (nth 4 v) (nth 5 v))) l)))
    )
  )
  l
)

(defun aku:hpos (bs / r pts)
  (foreach p bs (if (eq (car p) 'H) (setq r (cdr p))))
  (if r
    r
    (progn
      (setq pts (aku:pts bs))
      (list (+ (apply 'max (mapcar 'car pts)) 20.0)
            (/ (+ (apply 'min (mapcar 'cadr pts)) (apply 'max (mapcar 'cadr pts))) 2.0)))
  )
)

(defun aku:mkblock (it / nm sty bs hp ok)
  (setq *aku:hw* nil)
  (setq nm (aku:bname it) sty (aku:style) bs (aku:expand it (aku:places it)))
  (entmake (list '(0 . "BLOCK") (cons 2 nm)
                 (cons 70 (if (or (nth 2 it) (/= (nth 4 it) "")) 2 0))
                 '(10 0.0 0.0 0.0)))
  (foreach p bs (aku:mkprim p it sty))
  (if (nth 2 it)
    (progn (setq hp (aku:hpos bs))
           (aku:mkatt (car hp) (cadr hp) "H" "Высота установки" "" sty 100.0 9)))
  (if (setq ok (entmake '((0 . "ENDBLK"))))
    (vl-catch-all-apply 'vla-put-comments
      (list (vla-item (aku:blocks) nm) (strcat "AKUGO " *aku:ver*))))
  ok
)

;; T, если блок создан этой программой
(defun aku:ours-p (nm / b c)
  (and (tblsearch "BLOCK" nm)
       (not (vl-catch-all-error-p (setq b (vl-catch-all-apply 'vla-item (list (aku:blocks) nm)))))
       (setq c (vla-get-comments b))
       (wcmatch c "AKUGO*"))
)

(defun aku:ensure-block (it / nm)
  (setq nm (aku:bname it))
  (cond
    ((not (tblsearch "BLOCK" nm)) (aku:mkblock it))
    ((and (aku:ours-p nm)
          (/= (vla-get-comments (vla-item (aku:blocks) nm)) (strcat "AKUGO " *aku:ver*)))
     (aku:mkblock it))   ; свой блок другой версии — переопределить
  )
  (if (tblsearch "BLOCK" nm) nm)
)

(defun aku:layer (nm col)
  (if (not (tblsearch "LAYER" nm))
    (entmake (list '(0 . "LAYER") '(100 . "AcDbSymbolTableRecord") '(100 . "AcDbLayerTableRecord")
                   (cons 2 nm) '(70 . 0) (cons 62 col) '(6 . "Continuous"))))
  nm
)

;;; ---------- поиск стены ----------
(defun aku:find-wall (pu cap lay / pw c1 c2 ss i e fp d bd best eg)
  (setq pw (aku:w pu)
        c1 (list (- (car pu) cap) (- (cadr pu) cap))
        c2 (list (+ (car pu) cap) (+ (cadr pu) cap)))
  (if (setq ss (ssget "_C" c1 c2
                 (list '(0 . "LINE,LWPOLYLINE,POLYLINE,ARC,CIRCLE") (cons 8 *aku:wly*))))
    (repeat (setq i (sslength ss))
      (setq e (ssname ss (setq i (1- i))) eg (entget e))
      (if (not (member (strcase (cdr (assoc 8 eg))) (list "A-WALL-AXIS" (strcase lay))))
        (progn
          (setq fp (vlax-curve-getclosestpointto e pw)
                d  (distance (list (car pw) (cadr pw)) (list (car fp) (cadr fp))))
          (if (or (null bd) (< d bd)) (setq bd d best (list e fp)))
        )
      )
    )
  )
  best
)

;;; ---------- вставка ----------
(defun aku:space ()
  (if (= (getvar "CVPORT") 1) (vla-get-paperspace (aku:doc)) (vla-get-modelspace (aku:doc)))
)

;; подпись не вверх ногами относительно ПСК: разворот на 180° и выравнивание вправо,
;; чтобы она осталась с той же стороны от УГО
(defun aku:att-upright (a / r rel ap)
  (setq r (vla-get-rotation a) rel (aku:norm (- r (aku:ucsang))))
  (if (and (> rel (+ (/ pi 2.0) 1e-6)) (<= rel (+ (* 1.5 pi) 1e-6)))
    (progn
      (setq ap (vla-get-textalignmentpoint a))
      (vla-put-alignment a 11)            ; acAlignmentMiddleRight
      (vla-put-textalignmentpoint a ap)
      (vla-put-rotation a (- r pi))))
)

(defun aku:atts (o)
  (if (= (vla-get-hasattributes o) :vlax-true) (vlax-invoke o 'GetAttributes))
)

(defun aku:fix-atts (o hv th)
  (foreach a (aku:atts o)
    (if (= (strcase (vla-get-tagstring a)) "H")
      (progn (vla-put-textstring a hv) (vla-put-height a th)))
    (aku:att-upright a)
  )
)

;;; ---------- стыковка с соседними УГО ----------
;; габарит определения блока без атрибутов: (полуширина по X, ymin, ymax), с кешем
(defun aku:bext (nm / c mn mx ymn ymx a b)
  (if (setq c (assoc nm *aku:hw*))
    (cdr c)
    (progn
      (vlax-for e (vla-item (aku:blocks) nm)
        (if (/= (vla-get-objectname e) "AcDbAttributeDefinition")
          (if (not (vl-catch-all-error-p (vl-catch-all-apply 'vla-getboundingbox (list e 'a 'b))))
            (setq a (vlax-safearray->list a) b (vlax-safearray->list b)
                  mn  (if mn  (min mn  (car a))  (car a))
                  mx  (if mx  (max mx  (car b))  (car b))
                  ymn (if ymn (min ymn (cadr a)) (cadr a))
                  ymx (if ymx (max ymx (cadr b)) (cadr b))))))
      (setq c (if mn (list (max (abs mn) (abs mx)) ymn ymx) (list 36.0 0.0 72.0))
            *aku:hw* (cons (cons nm c) *aku:hw*))
      c))
)
(defun aku:halfw (nm) (car (aku:bext nm)))

;; ins, ang — расчётная вставка у стены; v — направление стены (ед.), n — нормаль в помещение.
;; Соседи: AKU_* с тем же поворотом, основание на той же линии. Если новый УГО
;; перекрывает соседа или до него меньше полуширины — сдвиг вдоль стены до касания краями.
(defun aku:snap (ins ang v n nm sc / hw cu R ss i o p ro d tt nb x best bd side)
  (setq hw (* sc (aku:halfw nm)) cu (trans ins 0 1) R (+ (* 6.0 hw) 300.0))
  (if (setq ss (ssget "_C" (list (- (car cu) R) (- (cadr cu) R)) (list (+ (car cu) R) (+ (cadr cu) R))
                      '((0 . "INSERT") (2 . "AKU_*"))))
    (repeat (setq i (sslength ss))
      (setq o  (vlax-ename->vla-object (ssname ss (setq i (1- i))))
            p  (vlax-get o 'InsertionPoint)
            ro (vla-get-rotation o)
            d  (mapcar '- (list (car p) (cadr p)) (list (car ins) (cadr ins))))
      (if (and (> (cos (- ro ang)) 0.9998)
               (< (abs (+ (* (car d) (car n)) (* (cadr d) (cadr n)))) 2.0))
        (setq nb (cons (list (+ (* (car d) (car v)) (* (cadr d) (cadr v)))
                             (* (abs (vla-get-xscalefactor o)) (aku:halfw (vla-get-effectivename o))))
                       nb)))))
  (setq x 0.0)
  ;; магнит: ближайший сосед, до которого меньше полуширины (или перекрытие)
  (foreach q nb
    (setq tt (car q))
    (if (and (< (- (abs (- tt x)) (+ (cadr q) hw)) hw)
             (or (null bd) (< (abs tt) bd)))
      (setq bd (abs tt) best q)))
  (if best
    (progn
      (setq side (if (> (car best) 0.0) -1.0 1.0)
            x (+ (car best) (* side (+ (cadr best) hw))))
      (foreach q nb
        (if (< (- (abs (- (car q) x)) (+ (cadr q) hw)) -0.5)
          (princ "\nВнимание: между соседними УГО не хватает места — перекрытие.")))))
  (list (+ (car ins) (* x (car v))) (+ (cadr ins) (* x (cadr v))) (caddr ins))
)

;; щит «от края»: сдвиг на полширины вдоль стены в сторону указанной точки
(defun aku:edge-shift (ins v pu hw / pd sg)
  (setq pd (getpoint pu "\nНаправление щита вдоль стены: "))
  (if pd
    (progn
      (setq pd (aku:w pd)
            sg (if (< (+ (* (- (car pd) (car ins)) (car v)) (* (- (cadr pd) (cadr ins)) (cadr v))) 0.0) -1.0 1.0))
      (list (+ (car ins) (* sg hw (car v))) (+ (cadr ins) (* sg hw (cadr v))) (caddr ins)))
    ins)
)

(defun aku:place-one (it nm pu lay / sc ofs w e fp der v n s ps ang ins o hv edge)
  (setq sc (distof *aku:scf*) ofs (distof *aku:ofs*)
        edge (and (aku:panel-p it) (= *aku:shi* "1")))
  (cond
    ((and (nth 2 it) (= *aku:wal* "1") (setq w (aku:find-wall pu (distof *aku:cap*) lay)))
     (setq e (car w) fp (cadr w)
           der (vlax-curve-getfirstderiv e (vlax-curve-getparamatpoint e fp))
           v (list (car der) (cadr der)))
     (setq v (mapcar '(lambda (x) (/ x (distance '(0 0) v))) v)
           n (list (- (cadr v)) (car v))
           s (mapcar '- (list (car (aku:w pu)) (cadr (aku:w pu))) (list (car fp) (cadr fp))))
     (if (< (distance '(0 0) s) 1e-3)
       (progn
         (setq ps (getpoint pu "\nСторона помещения: "))
         (if ps (setq ps (aku:w ps) s (mapcar '- (list (car ps) (cadr ps)) (list (car fp) (cadr fp)))))))
     (if (< (+ (* (car s) (car n)) (* (cadr s) (cadr n))) 0.0)
       (setq n (mapcar '- n)))
     (setq ang (- (atan (cadr n) (car n)) (/ pi 2.0))
           ins (list (+ (car fp) (* ofs (car n)))
                     (+ (cadr fp) (* ofs (cadr n)))
                     (caddr fp)))
     (cond
       (edge (setq ins (aku:edge-shift ins v pu (* sc (aku:halfw nm)))))
       ((= *aku:snp* "1") (setq ins (aku:snap ins ang v n nm sc)))))
    ((nth 2 it)
     (if (= *aku:wal* "1") (princ "\nСтена в радиусе захвата не найдена — ставлю свободно."))
     (setq ang (+ (aku:ucsang) (cond ((getangle pu "\nПоворот УГО <0>: ")) (0.0)))
           ins (aku:w pu))
     (if edge (setq ins (aku:edge-shift ins (list (cos ang) (sin ang)) pu (* sc (aku:halfw nm))))))
    (T (setq ang (aku:ucsang) ins (aku:w pu)))
  )
  (setq o (vla-insertblock (aku:space) (vlax-3d-point ins) nm sc sc sc ang))
  (vla-put-layer o lay)
  (setq hv (cond ((aku:panel-p it) (if (/= *aku:shh* "") (strcat "h=" *aku:shh*) ""))
                 ((and (nth 2 it) (/= *aku:hgt* "")) (strcat "h=" *aku:hgt*))
                 (T "")))
  (aku:fix-atts o hv (distof *aku:txt*))
  o
)

(defun aku:place-loop (it / nm lay p go r)
  (setq lay (aku:layer (nth 7 it) (nth 8 it)) nm (aku:ensure-block it) go T)
  (if (not nm) (progn (princ "\nНе удалось создать блок.") (setq go nil)))
  (while go
    (setq p (vl-catch-all-apply 'getpoint
              (list (strcat "\n" (cadr it)
                            (if (> (aku:places it) 1) (strcat " x" (itoa (aku:places it))) "")
                            (if (nth 2 it) ": точка у стены" ": точка")
                            " <Enter/Esc — в окно>: "))))
    (if (or (null p) (vl-catch-all-error-p p))
      (setq go nil)
      (progn
        (vla-startundomark (aku:doc))
        (setq r (vl-catch-all-apply 'aku:place-one (list it nm p lay)))
        (vla-endundomark (aku:doc))
        (if (vl-catch-all-error-p r)
          (princ (strcat "\nОшибка: " (vl-catch-all-error-message r))))
      )
    )
  )
)

;;; ---------- превью ----------
(defun aku:pv-xy (x y)
  (list (fix (+ (/ (nth 3 *aku:pv*) 2.0) (* (- x (nth 1 *aku:pv*)) (nth 0 *aku:pv*))))
        (fix (- (/ (nth 4 *aku:pv*) 2.0) (* (- y (nth 2 *aku:pv*)) (nth 0 *aku:pv*)))))
)
(defun aku:pv-line (x1 y1 x2 y2 c / a b)
  (setq a (aku:pv-xy x1 y1) b (aku:pv-xy x2 y2))
  (vector_image (car a) (cadr a) (car b) (cadr b) c)
)
(defun aku:pv-poly (pts c)
  (while (cdr pts)
    (aku:pv-line (caar pts) (cadar pts) (caadr pts) (cadadr pts) c)
    (setq pts (cdr pts)))
)

;; заливка контура построчно (в пикселях)
(defun aku:pv-fill (pts c / px y ymin ymax xs a b i x1 x2)
  (setq px (mapcar '(lambda (p) (aku:pv-xy (car p) (cadr p))) pts)
        ymin (apply 'min (mapcar 'cadr px)) ymax (apply 'max (mapcar 'cadr px)) y ymin)
  (while (<= y ymax)
    (setq xs nil i 0)
    (repeat (length px)
      (setq a (nth i px) b (nth (rem (1+ i) (length px)) px))
      (if (and (/= (cadr a) (cadr b))
               (< (min (cadr a) (cadr b)) (+ y 0.5))
               (>= (max (cadr a) (cadr b)) (+ y 0.5)))
        (setq xs (cons (+ (car a) (* (- (car b) (car a)) (/ (- (+ y 0.5) (cadr a)) (float (- (cadr b) (cadr a)))))) xs)))
      (setq i (1+ i)))
    (setq xs (vl-sort xs '<))
    (while (cdr xs)
      (setq x1 (fix (car xs)) x2 (fix (cadr xs)))
      (vector_image x1 y x2 y c)
      (setq xs (cddr xs)))
    (setq y (1+ y)))
)

(defun aku:preview (it / w h bs pts mnx mny mxx mxy s y0 x v a i tt p2)
  (setq w (dimx_tile "prev") h (dimy_tile "prev")
        bs (aku:expand it (aku:places it)) pts (aku:pts bs))
  (if (nth 2 it) (setq pts (append '((0.0 -15.0) (0.0 0.0)) pts)))
  (setq mnx (apply 'min (mapcar 'car pts)) mxx (apply 'max (mapcar 'car pts))
        mny (apply 'min (mapcar 'cadr pts)) mxy (apply 'max (mapcar 'cadr pts)))
  (setq s (min (/ (* w 0.8) (max (- mxx mnx) 1.0)) (/ (* h 0.8) (max (- mxy mny) 1.0))))
  (setq *aku:pv* (list s (/ (+ mnx mxx) 2.0) (/ (+ mny mxy) 2.0) w h))
  (start_image "prev")
  (fill_image 0 0 w h 0)
  (if (nth 2 it)
    (progn
      (setq y0 (cadr (aku:pv-xy 0.0 0.0)) x 0)
      (vector_image 0 y0 w y0 8)
      (while (< x w) (vector_image x y0 (- x 5) (+ y0 5) 8) (setq x (+ x 7)))))
  (foreach p bs
    (setq v (cdr p))
    (cond
      ((eq (car p) 'L) (aku:pv-line (nth 0 v) (nth 1 v) (nth 2 v) (nth 3 v) 7))
      ((eq (car p) 'A) (aku:pv-poly (aku:arcpts (nth 0 v) (nth 1 v) (nth 2 v) (nth 3 v) (nth 4 v)) 7))
      ((eq (car p) 'C) (aku:pv-poly (aku:arcpts (nth 0 v) (nth 1 v) (nth 2 v) 0.0 360.0) 7))
      ((eq (car p) 'P) (setq p2 (aku:bpts v)) (aku:pv-fill p2 7) (aku:pv-poly (append p2 (list (car p2))) 7))
      ((eq (car p) 'S)
       (setq p2 (aku:arcpts (nth 0 v) (nth 1 v) (nth 2 v) (nth 3 v) (nth 4 v)))
       (aku:pv-fill (cons (list (nth 0 v) (nth 1 v)) p2) 7))
      ((eq (car p) 'F)
       (aku:pv-fill (list (list (nth 0 v) (nth 1 v)) (list (nth 2 v) (nth 3 v)) (list (nth 4 v) (nth 5 v))) 7))
    )
  )
  (end_image)
)

(defun aku:info (it / nm)
  (setq nm (aku:bname it))
  (set_tile "inf"
    (strcat nm " · слой " (nth 7 it) (if (nth 2 it) " · к стене" " · потолок")
            (if (and (tblsearch "BLOCK" nm) (not (aku:ours-p nm))) " · СВОЙ блок" "")))
)

;;; ---------- окно ----------
(defun aku:dcl-lines ()
  (list
   "akugo : dialog { label = \"AKUGO — УГО на плане v1.8\";"
   " : row {"
   "  : list_box { key = \"lst\"; width = 40; height = 20; }"
   "  : column {"
   "   : image { key = \"prev\"; width = 32; height = 14; color = 0; }"
   "   : text { key = \"inf\"; width = 32; }"
   "  }"
   " }"
   " : boxed_column { label = \"Параметры\";"
   "  : row {"
   "   : edit_box { key = \"scf\"; label = \"Масштаб УГО (1 = 1:1, 2 = 2:1)\"; edit_width = 5; }"
   "   : button { key = \"scb\"; label = \"Применить ко всем на чертеже\"; }"
   "   : edit_box { key = \"mst\"; label = \"Мест\"; edit_width = 3; }"
   "  }"
   "  : row {"
   "   : edit_box { key = \"hgt\"; label = \"Высота установки, мм\"; edit_width = 6; }"
   "   : edit_box { key = \"txt\"; label = \"Текст высоты (AKHGT), мм\"; edit_width = 5; }"
   "  }"
   "  : row {"
   "   : toggle { key = \"wal\"; label = \"Ставить к стене\"; }"
   "   : toggle { key = \"snp\"; label = \"Стыковать краями\"; }"
   "   : toggle { key = \"frs\"; label = \"Показать рамки\"; }"
   "   : edit_box { key = \"ofs\"; label = \"Отступ, мм\"; edit_width = 5; }"
   "   : edit_box { key = \"cap\"; label = \"Захват, мм\"; edit_width = 5; }"
   "  }"
   "  : edit_box { key = \"wly\"; label = \"Слои стен (маска)\"; edit_width = 20; }"
   " }"
   " : boxed_column { label = \"Щит\";"
   "  : row {"
   "   : radio_row { key = \"shk\";"
   "    : radio_button { key = \"shk0\"; label = \"Накладной\"; }"
   "    : radio_button { key = \"shk1\"; label = \"Встраиваемый\"; }"
   "   }"
   "   : radio_row { key = \"shi\";"
   "    : radio_button { key = \"shi0\"; label = \"По центру\"; }"
   "    : radio_button { key = \"shi1\"; label = \"От края\"; }"
   "   }"
   "  }"
   "  : row {"
   "   : edit_box { key = \"shw\"; label = \"Ширина, мм\"; edit_width = 5; }"
   "   : edit_box { key = \"shd\"; label = \"Глубина, мм\"; edit_width = 5; }"
   "   : edit_box { key = \"shh\"; label = \"Высота, мм\"; edit_width = 5; }"
   "   : button { key = \"shb\"; label = \"Поставить щит\"; width = 16; }"
   "  }"
   " }"
   " : row {"
   "  : button { key = \"accept\"; label = \"Поставить\"; is_default = true; width = 14; }"
   "  : button { key = \"cancel\"; label = \"Выход\"; is_cancel = true; width = 14; }"
   " }"
   " : errtile { width = 40; }"
   "}"
  )
)

(defun aku:write-dcl ( / fn f)
  (setq fn (strcat (getvar "TEMPPREFIX") "akugo_v18.dcl") f (open fn "w"))
  (foreach l (aku:dcl-lines) (write-line l f))
  (close f)
  fn
)

(defun aku:tiles-mode (it)
  (mode_tile "hgt" (if (nth 2 it) 0 1))
  (mode_tile "mst" (if (aku:multi-p it) 0 1))
)

(defun aku:on-list (v r / it)
  (setq *aku:idx* (atoi v) it (nth *aku:idx* *aku:lib*))
  (set_tile "hgt" (nth 3 it))
  (aku:tiles-mode it)
  (aku:preview it)
  (aku:info it)
  (if (= r 4) (aku:on-ok))
)

;; число мест поменяли — перерисовать превью
(defun aku:on-mst (v / n)
  (setq n (atoi v))
  (if (and (>= n 1) (<= n 6))
    (progn (setq *aku:mst* (itoa n))
           (aku:preview (nth *aku:idx* *aku:lib*))
           (aku:info (nth *aku:idx* *aku:lib*))))
)

;; общие поля окна -> глобальные; nil, если ошибка (текст ошибки уже показан)
(defun aku:read-common ( / scf ofs cap txt mst)
  (setq scf (distof (get_tile "scf")) ofs (distof (get_tile "ofs")) cap (distof (get_tile "cap"))
        txt (distof (get_tile "txt")) mst (atoi (get_tile "mst")))
  (cond
    ((not (and scf (> scf 0.0))) (set_tile "error" "Масштаб УГО: число больше 0") nil)
    ((not (and ofs (>= ofs 0.0))) (set_tile "error" "Отступ: число 0 или больше") nil)
    ((not (and cap (> cap 0.0))) (set_tile "error" "Захват: число больше 0") nil)
    ((not (and txt (> txt 0.0))) (set_tile "error" "Высота текста: число больше 0") nil)
    ((not (and (>= mst 1) (<= mst 6))) (set_tile "error" "Мест: от 1 до 6") nil)
    (T
     (setq *aku:scf* (get_tile "scf") *aku:ofs* (get_tile "ofs") *aku:cap* (get_tile "cap")
           *aku:txt* (get_tile "txt") *aku:mst* (itoa mst)
           *aku:hgt* (vl-string-trim " " (get_tile "hgt"))
           *aku:wal* (get_tile "wal") *aku:snp* (get_tile "snp")
           *aku:wly* (if (= (vl-string-trim " " (get_tile "wly")) "") "*" (vl-string-trim " " (get_tile "wly")))
           *aku:idx* (atoi (get_tile "lst"))
           *aku:shk* (if (= (get_tile "shk") "shk1") "1" "0")
           *aku:shi* (if (= (get_tile "shi") "shi1") "1" "0")
           *aku:shw* (vl-string-trim " " (get_tile "shw"))
           *aku:shd* (vl-string-trim " " (get_tile "shd"))
           *aku:shh* (vl-string-trim " " (get_tile "shh")))
     (aku:save-settings)
     T)
  )
)

(defun aku:on-ok () (if (aku:read-common) (done_dialog 1)))

(defun aku:on-panel ( / w d)
  (setq w (distof (get_tile "shw")) d (distof (get_tile "shd")))
  (cond
    ((not (and w (> w 0.0) (= (fix w) w))) (set_tile "error" "Ширина щита: целое число мм больше 0"))
    ((not (and d (> d 0.0) (= (fix d) d))) (set_tile "error" "Глубина щита: целое число мм больше 0"))
    ((aku:read-common) (done_dialog 2))
  )
)

(defun aku:dlg-init ( / it)
  (start_list "lst")
  (foreach it *aku:lib* (add_list (cadr it)))
  (end_list)
  (setq it (nth *aku:idx* *aku:lib*))
  (set_tile "lst" (itoa *aku:idx*))
  (set_tile "scf" *aku:scf*) (set_tile "ofs" *aku:ofs*) (set_tile "hgt" *aku:hgt*)
  (set_tile "txt" *aku:txt*) (set_tile "mst" *aku:mst*)
  (set_tile "cap" *aku:cap*) (set_tile "wal" *aku:wal*) (set_tile "wly" *aku:wly*) (set_tile "snp" *aku:snp*)
  (aku:tiles-mode it)
  (aku:preview it)
  (aku:info it)
  (action_tile "lst" "(aku:on-list $value $reason)")
  (action_tile "mst" "(aku:on-mst $value)")
  (set_tile "shk" (if (= *aku:shk* "1") "shk1" "shk0"))
  (set_tile "shi" (if (= *aku:shi* "1") "shi1" "shi0"))
  (set_tile "shw" *aku:shw*) (set_tile "shd" *aku:shd*) (set_tile "shh" *aku:shh*)
  (set_tile "frs" *aku:frs*)
  (action_tile "frs" "(setq *aku:frs* $value) (aku:putenv \"FRS\" $value)")
  (action_tile "shb" "(aku:on-panel)")
  (action_tile "scb" "(if (aku:read-common) (done_dialog 3))")
  (action_tile "accept" "(aku:on-ok)")
  (action_tile "cancel" "(done_dialog 0)")
)

;;; ---------- рамки и подсчёт ----------
;;; Рамка хранится в XDATA приложения AKUFRM у каждого УГО-участника:
;;;   (1000 . <id рамки>) (1000 . <тип: У / Г / В>)
;;; id = дескриптор (handle) первого участника. УГО без XDATA = своя рамка.
;;; Число постов рамки = сумма мест участников (розетка x2 = 2 поста).

;; не ставятся в рамку
(setq *aku:noframe* (quote ("ROZN" "ROZWN" "TPN" "KR" "KRW" "VYO" "VYS" "UTPV" "SV")))   ; VKO, VKS — кабельвывод в рамку (с v1.6.1)

;; "AKU_ROZ_3" -> ("ROZ" 3); "AKU_SHN_400x120" -> ("SHN_400x120" 1); не наш -> nil
(defun aku:parse-name (nm / s ps sf)
  (if (wcmatch (strcase nm) "AKU_*")
    (progn
      (setq s (substr nm 5))
      (if (and (not (wcmatch s "SH[NV]_*"))
               (setq ps (vl-string-position (ascii "_") s nil T))
               (wcmatch (setq sf (substr s (+ ps 2))) "#,##"))
        (list (substr s 1 ps) (atoi sf))
        (list s 1))))
)

(defun aku:item-by-code (code / r)
  (foreach it *aku:lib* (if (= (car it) code) (setq r it)))
  r
)

(defun aku:framed-p (code)
  (and (not (member code *aku:noframe*)) (not (wcmatch code "SH[NV]_*")) (aku:item-by-code code))
)

(defun aku:hval (o / r)
  (foreach a (aku:atts o) (if (= (strcase (vla-get-tagstring a)) "H") (setq r (vla-get-textstring a))))
  (if r r "")
)

(defun aku:frm-get (e / x)
  (if (setq x (cdr (assoc -3 (entget e '("AKUFRM")))))
    (mapcar 'cdr (cdr (car x))))   ; (id тип)
)

(defun aku:frm-set (e id tp)
  (regapp "AKUFRM")
  (entmod (append (entget e) (list (list -3 (list "AKUFRM" (cons 1000 id) (cons 1000 tp))))))
)

;; выбранные / все УГО, которые ставятся в рамку -> список записей
;; (ename code мест WCS-точка поворот полуширина высота)
;; запись УГО: (ename код мест точка поворот полуширина H имя_блока масштаб); не УГО -> nil
(defun aku:rec (e / o pn)
  (setq o (vlax-ename->vla-object e) pn (aku:parse-name (vla-get-effectivename o)))
  (if pn
    (list e (car pn) (cadr pn) (vlax-get o 'InsertionPoint) (vla-get-rotation o)
          (* (abs (vla-get-xscalefactor o)) (aku:halfw (vla-get-effectivename o)))
          (strcase (aku:hval o))
          (vla-get-effectivename o) (abs (vla-get-xscalefactor o))))
)

(defun aku:framed-list (ss / i r q)
  (if ss
    (repeat (setq i (sslength ss))
      (setq q (aku:rec (ssname ss (setq i (1- i)))))
      (if (and q (aku:framed-p (cadr q))) (setq r (cons q r)))))
  r
)

;; геометрия группы УГО (рамки): (p0 v n tmin tmax ymx) — вдоль стены от tmin до tmax,
;; от грани стены до ymx, в осях первого УГО
(defun aku:grp-geom (mem / r0 ro v n p0 tmin tmax ymx d t1 ex)
  (setq r0 (car mem) ro (nth 4 r0)
        v (list (cos ro) (sin ro)) n (list (- (sin ro)) (cos ro)) p0 (nth 3 r0))
  (foreach r mem
    (setq d  (mapcar '- (nth 3 r) p0)
          t1 (+ (* (car d) (car v)) (* (cadr d) (cadr v)))
          ex (aku:bext (nth 7 r))
          tmin (if tmin (min tmin (- t1 (nth 5 r))) (- t1 (nth 5 r)))
          tmax (if tmax (max tmax (+ t1 (nth 5 r))) (+ t1 (nth 5 r)))
          ymx  (if ymx (max ymx (* (nth 8 r) (caddr ex))) (* (nth 8 r) (caddr ex)))))
  (list p0 v n tmin tmax ymx)
)

;; 2D-точка для LWPOLYLINE
(defun aku:p2 (p) (list (car p) (cadr p)))

;; точка в осях группы
(defun aku:gpt (g tq yq)
  (list (+ (car (nth 0 g)) (* tq (car (nth 1 g))) (* yq (car (nth 2 g))))
        (+ (cadr (nth 0 g)) (* tq (cadr (nth 1 g))) (* yq (cadr (nth 2 g))))
        (if (caddr (nth 0 g)) (caddr (nth 0 g)) 0.0))
)

;; соседи: одинаковый поворот, основание на одной линии, края касаются (±1 мм), одна высота
(defun aku:adjacent-p (a b) (aku:touch-p a b T))

;; касание краями на одной грани; hq — требовать одинаковую высоту
(defun aku:touch-p (a b hq / ro d v n)
  (setq ro (nth 4 a)
        d (mapcar '- (list (car (nth 3 b)) (cadr (nth 3 b))) (list (car (nth 3 a)) (cadr (nth 3 a))))
        v (list (cos ro) (sin ro)) n (list (- (sin ro)) (cos ro)))
  (and (> (cos (- (nth 4 b) ro)) 0.9998)
       (< (abs (+ (* (car d) (car n)) (* (cadr d) (cadr n)))) 2.0)
       (<= (abs (+ (* (car d) (car v)) (* (cadr d) (cadr v)))) (+ (nth 5 a) (nth 5 b) 1.0))
       (or (not hq) (= (nth 6 a) (nth 6 b))))
)

;; корень в системе непересекающихся множеств
(defun aku:uf-root (par x) (while (/= (nth x par) x) (setq x (nth x par))) x)

;; заменить элемент списка с индексом k на значение v
(defun aku:subst-nth (l k v / i r)
  (setq i 0)
  (foreach x l (setq r (cons (if (= i k) v x) r) i (1+ i)))
  (reverse r)
)

;; автоподбор: цепочки соседей -> рамки; возвращает число рамок
(defun aku:frames-auto (lst / n par i j ri rj k grp id tp)
  (setq n (length lst) i 0)
  (repeat n (setq par (cons i par) i (1+ i)))
  (setq par (reverse par) i 0)
  (repeat n
    (setq j (1+ i))
    (repeat (- n i 1)
      (if (aku:adjacent-p (nth i lst) (nth j lst))
        (progn
          (setq ri (aku:uf-root par i) rj (aku:uf-root par j))
          (if (/= ri rj) (setq par (aku:subst-nth par ri rj)))))
      (setq j (1+ j)))
    (setq i (1+ i)))
  (setq i 0)
  (repeat n
    (setq k (aku:uf-root par i)
          grp (if (assoc k grp)
                (subst (append (assoc k grp) (list i)) (assoc k grp) grp)
                (cons (list k i) grp))
          i (1+ i)))
  (foreach g grp
    (setq id (cdr (assoc 5 (entget (car (nth (cadr g) lst)))))
          tp (cond ((cadr (aku:frm-get (car (nth (cadr g) lst))))) ("У")))
    (foreach m (cdr g) (aku:frm-set (car (nth m lst)) id tp)))
  (length grp)
)

(defun aku:all-framed () (aku:framed-list (ssget "_X" '((0 . "INSERT") (2 . "AKU_*")))))

;; новые УГО (без данных рамки) присоединяются к соседней рамке или образуют свои;
;; существующие рамки не перестраиваются
(defun aku:frames-attach (lst / n par i j fl ri rj k grp id tp old)
  (setq n (length lst) i 0 fl (mapcar '(lambda (r) (aku:frm-get (car r))) lst))
  (repeat n (setq par (cons i par) i (1+ i)))
  (setq par (reverse par) i 0)
  (repeat n
    (setq j (1+ i))
    (repeat (- n i 1)
      (if (and (or (null (nth i fl)) (null (nth j fl)))
               (aku:adjacent-p (nth i lst) (nth j lst)))
        (progn
          (setq ri (aku:uf-root par i) rj (aku:uf-root par j))
          (if (/= ri rj) (setq par (aku:subst-nth par ri rj)))))
      (setq j (1+ j)))
    (setq i (1+ i)))
  (setq i 0)
  (repeat n
    (setq k (aku:uf-root par i)
          grp (if (assoc k grp) (subst (append (assoc k grp) (list i)) (assoc k grp) grp) (cons (list k i) grp))
          i (1+ i)))
  (foreach g grp
    (setq old nil)
    (foreach m (cdr g) (if (and (nth m fl) (null old)) (setq old (nth m fl))))
    (setq id (if old (car old) (cdr (assoc 5 (entget (car (nth (cadr g) lst))))))
          tp (if old (cadr old) "У"))
    (foreach m (cdr g) (if (null (nth m fl)) (aku:frm-set (car (nth m lst)) id tp))))
)

;; рамки: группы (id запись запись …)
(defun aku:frames-groups (lst / fr id)
  (foreach r lst
    (setq id (cond ((car (aku:frm-get (car r)))) ((cdr (assoc 5 (entget (car r))))))
          fr (if (assoc id fr) (subst (append (assoc id fr) (list r)) (assoc id fr) fr) (cons (list id r) fr))))
  fr
)

(defun aku:frames-clear ( / ss i)
  (if (setq ss (ssget "_X" '((0 . "LWPOLYLINE") (-3 ("AKUFRM")))))
    (repeat (setq i (sslength ss)) (entdel (ssname ss (setq i (1- i))))))
)

;; обвод рамки на плане: от грани стены до верха УГО + 6 мм, по краям крайних УГО + 6 мм
(defun aku:frames-draw ( / lay m g)
  (aku:frames-clear)
  (setq lay (aku:layer "5-рамки" 220) m 6.0)
  (regapp "AKUFRM")
  (foreach fg (aku:frames-groups (aku:all-framed))
    (setq g (aku:grp-geom (cdr fg)))
    (entmake
      (list '(0 . "LWPOLYLINE") '(100 . "AcDbEntity") (cons 8 lay) '(100 . "AcDbPolyline")
            '(90 . 4) '(70 . 1)
            (cons 10 (aku:p2 (aku:gpt g (- (nth 3 g) m) 0.0))) (cons 10 (aku:p2 (aku:gpt g (+ (nth 4 g) m) 0.0)))
            (cons 10 (aku:p2 (aku:gpt g (+ (nth 4 g) m) (+ (nth 5 g) m)))) (cons 10 (aku:p2 (aku:gpt g (- (nth 3 g) m) (+ (nth 5 g) m))))
            (list -3 (list "AKUFRM" (cons 1000 "OUTLINE") (cons 1000 (car fg)))))))
)

;; галочка «Показать рамки»: обновить или убрать обводы
(defun aku:frames-apply ()
  (vla-startundomark (aku:doc))
  (if (= *aku:frs* "1")
    (progn (aku:frames-attach (aku:all-framed)) (aku:frames-draw))
    (aku:frames-clear))
  (vla-endundomark (aku:doc))
)

(defun c:AKFRAME ( / kw ss lst id tp ids n)
  (aku:load-settings)
  (initget "Авто Объединить Разбить Тип")
  (setq kw (cond ((getkword "\nРамки [Авто/Объединить/Разбить/Тип] <Авто>: ")) ("Авто")))
  (if (= kw "Тип")
    (progn
      (initget "Универсальная Горизонтальная Вертикальная")
      (setq tp (cond ((getkword "\nТип рамки [Универсальная/Горизонтальная/Вертикальная] <Универсальная>: "))
                     ("Универсальная"))
            tp (substr tp 1 1))))
  (princ (if (= kw "Авто") "\nВыберите область (Enter — весь чертёж): " "\nВыберите УГО: "))
  (setq ss (ssget '((0 . "INSERT") (2 . "AKU_*"))))
  (if (and (null ss) (= kw "Авто")) (setq ss (ssget "_X" '((0 . "INSERT") (2 . "AKU_*")))))
  (setq lst (aku:framed-list ss))
  (vla-startundomark (aku:doc))
  (cond
    ((null lst) (princ "\nНет УГО, которые ставятся в рамку."))
    ((= kw "Авто")
     (princ (strcat "\nРамок: " (itoa (aku:frames-auto lst)) " (из " (itoa (length lst)) " УГО).")))
    ((= kw "Объединить")
     (setq id (cdr (assoc 5 (entget (car (last lst)))))
           tp (cond ((cadr (aku:frm-get (car (last lst))))) ("У")))
     (foreach r lst (aku:frm-set (car r) id tp))
     (princ (strcat "\nОбъединено в одну рамку: " (itoa (length lst)) " УГО.")))
    ((= kw "Разбить")
     (foreach r lst (aku:frm-set (car r) (cdr (assoc 5 (entget (car r)))) "У"))
     (princ (strcat "\nРазбито на однопостовые: " (itoa (length lst)) " УГО.")))
    ((= kw "Тип")
     ;; тип меняется у всей рамки, даже если выбрана её часть
     (foreach r lst (setq id (cond ((car (aku:frm-get (car r)))) ((cdr (assoc 5 (entget (car r)))))))
                    (if (not (member id ids)) (setq ids (cons id ids))))
     (setq n 0)
     (foreach r (aku:all-framed)
       (if (member (cond ((car (aku:frm-get (car r)))) ((cdr (assoc 5 (entget (car r)))))) ids)
         (progn (aku:frm-set (car r) (cond ((car (aku:frm-get (car r)))) ((cdr (assoc 5 (entget (car r)))))) tp)
                (setq n (1+ n)))))
     (princ (strcat "\nТип «" tp "» задан для " (itoa (length ids)) " рамок (" (itoa n) " УГО)."))))
  (if (= *aku:frs* "1") (aku:frames-draw))
  (vla-endundomark (aku:doc))
  (princ)
)

;; увеличить счётчик в ассоциативном списке
(defun aku:inc (key k al / c)
  (if (setq c (assoc key al)) (subst (cons key (+ (cdr c) k)) c al) (cons (cons key k) al))
)

(defun aku:tname (tp)
  (cond ((= tp "Г") "горизонтальная") ((= tp "В") "вертикальная") (T "универсальная"))
)

(defun c:AKCOUNT ( / ss i e o pn it nm mech frm fr id fx rows f fn pt tbl r th bad)
  (aku:load-settings)
  (princ "\nВыберите область подсчёта (Enter — весь чертёж): ")
  (if (not (setq ss (ssget '((0 . "INSERT") (2 . "AKU_*")))))
    (setq ss (ssget "_X" '((0 . "INSERT") (2 . "AKU_*")))))
  (if ss
    (repeat (setq i (sslength ss))
      (setq e (ssname ss (setq i (1- i))) o (vlax-ename->vla-object e)
            pn (aku:parse-name (vla-get-effectivename o)))
      (if pn
        (progn
          (setq it (aku:item-by-code (car pn))
                nm (cond (it (cadr it))
                         ((wcmatch (car pn) "SHN_*") (strcat "Щит накладной " (substr (car pn) 5)))
                         ((wcmatch (car pn) "SHV_*") (strcat "Щит встраиваемый " (substr (car pn) 5)))
                         (T (car pn)))
                mech (aku:inc nm (cadr pn) mech))
          (if (aku:framed-p (car pn))
            (setq fx (aku:frm-get e)
                  id (cond ((car fx)) ((cdr (assoc 5 (entget e)))))
                  fr (if (assoc id fr)
                       (subst (list id (+ (cadr (assoc id fr)) (cadr pn)) (caddr (assoc id fr))) (assoc id fr) fr)
                       (cons (list id (cadr pn) (cond ((cadr fx)) ("У"))) fr))))))))
  (foreach x fr
    (if (> (cadr x) 5) (setq bad (1+ (cond (bad) (0)))))
    (setq frm (aku:inc (strcat "Рамка " (aku:tname (caddr x)) " " (itoa (cadr x)) "-постовая") 1 frm)))
  (setq mech (vl-sort mech '(lambda (a b) (< (car a) (car b))))
        frm  (vl-sort frm  '(lambda (a b) (< (car a) (car b)))))
  (setq rows (append (list (cons "Механизмы" nil)) mech (list (cons "Рамки" nil)) frm))
  ;; в командную строку
  (foreach r rows (princ (strcat "\n" (car r) (if (cdr r) (strcat " — " (itoa (cdr r))) ""))))
  (if bad (princ (strcat "\nВнимание: рамок больше чем на 5 постов — " (itoa bad) ". Проверьте AKFRAME.")))
  ;; CSV рядом с чертежом (кодировка ANSI, разделитель ;)
  (setq fn (strcat (getvar "DWGPREFIX") (vl-filename-base (getvar "DWGNAME")) "_ugo.csv"))
  (if (setq f (open fn "w"))
    (progn
      (write-line "Наименование;Кол-во" f)
      (foreach r rows (write-line (strcat (car r) ";" (if (cdr r) (itoa (cdr r)) "")) f))
      (close f)
      (princ (strcat "\nCSV: " fn)))
    (princ (strcat "\nНе удалось записать " fn)))
  ;; таблица в чертёж
  (if (and rows (setq pt (getpoint "\nТочка вставки таблицы <без таблицы>: ")))
    (progn
      (setq th (distof *aku:txt*))
      (setq r (vl-catch-all-apply
        '(lambda ( / k)
           (setq tbl (vla-addtable (aku:space) (vlax-3d-point (aku:w pt)) (+ 2 (length rows)) 2
                                   (* 2.0 th) (* 30.0 th)))
           (vla-put-regeneratetablesuppressed tbl :vlax-true)
           (vla-setcolumnwidth tbl 1 (* 6.0 th))
           (vla-settext tbl 0 0 "Подсчёт УГО")
           (vla-settext tbl 1 0 "Наименование") (vla-settext tbl 1 1 "Кол-во")
           (setq k 2)
           (foreach x rows
             (vla-settext tbl k 0 (car x))
             (if (cdr x) (vla-settext tbl k 1 (itoa (cdr x))))
             (setq k (1+ k)))
           (setq k 0)
           (repeat (+ 2 (length rows))
             (vla-setcelltextheight tbl k 0 th) (vla-setcelltextheight tbl k 1 th) (setq k (1+ k)))
           (vla-put-regeneratetablesuppressed tbl :vlax-false))))
      (if (vl-catch-all-error-p r) (princ (strcat "\nТаблица не создана: " (vl-catch-all-error-message r))))))
  (princ)
)

;;; ---------- масштаб УГО после вставки ----------
;; переставить стрелки выносок высоты по текущему положению рамок
(defun aku:leaders-refresh ( / ss i e x k ml recs mem g p1 vt)
  (if (setq ss (ssget "_X" '((0 . "MULTILEADER") (-3 ("AKUHGT")))))
    (progn
      (setq recs (mapcar '(lambda (q) (cons (aku:hkey (car q)) q))
                         (vl-remove nil (mapcar 'aku:rec (aku:ss->list (ssget "_X" '((0 . "INSERT") (2 . "AKU_*"))))))))
      (repeat (setq i (sslength ss))
        (setq e (ssname ss (setq i (1- i)))
              x (cdr (assoc -3 (entget e '("AKUHGT"))))
              k (if x (cdr (cadr (car x))))
              mem nil)
        (foreach q recs (if (= (car q) k) (setq mem (cons (cdr q) mem))))
        (if mem
          (progn
            (setq g (aku:grp-geom mem)
                  p1 (aku:gpt g (/ (+ (nth 3 g) (nth 4 g)) 2.0) (+ (nth 5 g) 6.0))
                  ml (vlax-ename->vla-object e)
                  vt (vl-catch-all-apply 'vlax-invoke (list ml 'GetLeaderLineVertices 0)))
            (if (and vt (not (vl-catch-all-error-p vt)) (>= (length vt) 3))
              (vl-catch-all-apply 'vlax-invoke
                (list ml 'SetLeaderLineVertices 0 (append p1 (cdddr vt))))))))))
)

(defun aku:ss->list (ss / i r)
  (if ss (repeat (setq i (sslength ss)) (setq r (cons (ssname ss (setq i (1- i))) r))))
  r
)

;; все УГО чертежа -> масштаб sc; цепочки вплотную стоящих УГО перепаковываются вокруг своего
;; центра, чтобы остаться вплотную; щиты (натуральный размер) не масштабируются
(defun aku:rescale-all (sc / lst n par i j ri rj k grp g tc tot pos q hw2 o cnt)
  (setq lst (vl-remove nil (mapcar 'aku:rec (aku:ss->list (ssget "_X" '((0 . "INSERT") (2 . "AKU_*"))))))
        n (length lst) i 0 cnt 0)
  (repeat n (setq par (cons i par) i (1+ i)))
  (setq par (reverse par) i 0)
  (repeat n
    (setq j (1+ i))
    (repeat (- n i 1)
      (if (aku:touch-p (nth i lst) (nth j lst) nil)
        (progn (setq ri (aku:uf-root par i) rj (aku:uf-root par j))
               (if (/= ri rj) (setq par (aku:subst-nth par ri rj)))))
      (setq j (1+ j)))
    (setq i (1+ i)))
  (setq i 0)
  (repeat n
    (setq k (aku:uf-root par i)
          grp (if (assoc k grp) (subst (append (assoc k grp) (list i)) (assoc k grp) grp) (cons (list k i) grp))
          i (1+ i)))
  (vla-startundomark (aku:doc))
  (foreach gr grp
    (setq q (mapcar '(lambda (m) (nth m lst)) (cdr gr))
          g (aku:grp-geom q))
    ;; порядок вдоль стены
    (setq q (vl-sort q '(lambda (a b)
                          (< (+ (* (- (car (nth 3 a)) (car (nth 0 g))) (car (nth 1 g))) (* (- (cadr (nth 3 a)) (cadr (nth 0 g))) (cadr (nth 1 g))))
                             (+ (* (- (car (nth 3 b)) (car (nth 0 g))) (car (nth 1 g))) (* (- (cadr (nth 3 b)) (cadr (nth 0 g))) (cadr (nth 1 g))))))))
    (setq tc (/ (+ (nth 3 g) (nth 4 g)) 2.0) tot 0.0)
    (foreach r q (setq tot (+ tot (* 2.0 (aku:new-hw r sc)))))
    (setq pos (- tc (/ tot 2.0)))
    (foreach r q
      (setq hw2 (aku:new-hw r sc) o (vlax-ename->vla-object (car r))
            pos (+ pos hw2))
      (vla-put-insertionpoint o
        (vlax-3d-point
          (aku:gpt g pos (+ (* (- (car (nth 3 r)) (car (nth 0 g))) (car (nth 2 g)))
                            (* (- (cadr (nth 3 r)) (cadr (nth 0 g))) (cadr (nth 2 g)))))))
      (if (not (wcmatch (nth 1 r) "SH[NV]_*"))
        (progn (vla-put-xscalefactor o sc) (vla-put-yscalefactor o sc) (vla-put-zscalefactor o sc)
               (setq cnt (1+ cnt))))
      (setq pos (+ pos hw2))))
  (aku:leaders-refresh)
  (if (= *aku:frs* "1") (aku:frames-draw))
  (vla-endundomark (aku:doc))
  (princ (strcat "\nМасштаб " (rtos sc 2 2) " применён к " (itoa cnt) " УГО."))
)

;; полуширина УГО после смены масштаба (щит не меняется)
(defun aku:new-hw (r sc)
  (if (wcmatch (nth 1 r) "SH[NV]_*") (nth 5 r) (* sc (aku:halfw (nth 7 r))))
)

;;; ---------- команды ----------
(defun c:AKUGO ( / fn id res go)
  (aku:load-settings)
  (setq fn (aku:write-dcl) go T)
  (while go
    (setq id (load_dialog fn))
    (cond
      ((< id 0) (princ "\nНе загрузился DCL.") (setq go nil))
      ((not (new_dialog "akugo" id)) (unload_dialog id) (princ "\nНет диалога akugo.") (setq go nil))
      (T
       (aku:dlg-init)
       (setq res (start_dialog))
       (unload_dialog id)
       (cond
         ((= res 1) (aku:place-loop (nth *aku:idx* *aku:lib*)))
         ((= res 2) (aku:place-loop (aku:panel-item)))
         ((= res 3) (aku:rescale-all (distof *aku:scf*)))
         (T (setq go nil)))
       (aku:frames-apply))
    )
  )
  (princ)
)

;;; ---------- высоты: выноски ----------
;;; Высота задаётся на рамку: выноска одна на рамку (УГО вне рамки — сам себе рамка).
;;; Стрелка — в середину кромки рамки со стороны помещения (как обвод рамки, +6 мм).
;;; MLEADER (мультивыноска) в текущем стиле, текст «h=<мм>»; размеры — из стиля.
;;; XDATA AKUHGT на выноске = ключ рамки; новая выноска к той же рамке заменяет старую.
;;; Значение пишется в атрибут H всех УГО рамки (рамки и подсчёт видят то же число).

(defun aku:hnum (o / v)
  (setq v (aku:hval o))
  (if (wcmatch v "h=*") (substr v 3) v)
)

(defun aku:set-h (o v)
  (foreach a (aku:atts o)
    (if (= (strcase (vla-get-tagstring a)) "H") (vla-put-textstring a (if (= v "") "" (strcat "h=" v)))))
)

;; ключ рамки УГО: id рамки или собственный дескриптор
(defun aku:hkey (e / q id)
  (setq q (aku:rec e))
  (if (and q (aku:framed-p (cadr q)) (setq id (car (aku:frm-get e))))
    id
    (cdr (assoc 5 (entget e))))
)

;; записи всех УГО рамки, к которой относится УГО e
(defun aku:frame-of (e / q k r)
  (setq q (aku:rec e))
  (if (and q (aku:framed-p (cadr q)))
    (progn
      (aku:frames-attach (aku:all-framed))      ; у новых УГО появятся данные рамки
      (setq k (aku:hkey e))
      (foreach x (aku:all-framed) (if (= (aku:hkey (car x)) k) (setq r (cons x r))))
      (if r r (list q)))
    (list q))
)

;; выноски с ключом k
(defun aku:hleaders (k / ss i e r x)
  (if (setq ss (ssget "_X" '((0 . "MULTILEADER") (-3 ("AKUHGT")))))
    (repeat (setq i (sslength ss))
      (setq e (ssname ss (setq i (1- i)))
            x (cdr (assoc -3 (entget e '("AKUHGT")))))
      (if (and x (= (cdr (cadr (car x))) k)) (setq r (cons e r)))))
  r
)

;; p1 — стрелка, p2 — точка текста (МСК). Полка длиной в высоту текста, в сторону текста.
(defun aku:mleader (p1 p2 txt lay dg / arr ml th dir)
  (setq arr (vlax-make-safearray vlax-vbDouble '(0 . 5)))
  (vlax-safearray-fill arr (append p1 p2))
  (setq ml (vla-addmleader (aku:space) (vlax-make-variant arr) 0))
  (vla-put-textstring ml txt)
  (vla-put-layer ml lay)
  ;; полка (только без образца): по оси X ПСК в сторону текста
  (if dg (progn
  (setq th (vl-catch-all-apply 'vla-get-textheight (list ml))
        dir (trans (list (if (>= (car (trans p2 0 1)) (car (trans p1 0 1))) 1.0 -1.0) 0.0 0.0) 1 0 T))
  (vl-catch-all-apply 'vla-put-doglegged (list ml :vlax-true))
  (if (and th (not (vl-catch-all-error-p th)) (> th 0.0))
    (vl-catch-all-apply 'vla-put-dogleglength (list ml (* 1.5 th))))
  (vl-catch-all-apply 'vla-setdoglegdirection (list ml 0 (vlax-3d-point dir)))))
  ml
)

;; образец выноски: хранится в чертеже (vlax-ldata), его свойства копируются MATCHPROP
(defun aku:sample-get ( / h e)
  (if (and (setq h (vlax-ldata-get "AKUGO" "MLSAMPLE")) (setq e (handent h)) (entget e)) e)
)

(defun aku:sample-pick ( / s)
  (setq s (vl-catch-all-apply 'entsel (list "\nОбразец — выберите готовую выноску <по стилю>: ")))
  (cond
    ((or (null s) (vl-catch-all-error-p s)) (vlax-ldata-put "AKUGO" "MLSAMPLE" "") nil)
    ((/= (cdr (assoc 0 (entget (car s)))) "MULTILEADER") (princ "\nЭто не мультивыноска.") nil)
    (T (vlax-ldata-put "AKUGO" "MLSAMPLE" (cdr (assoc 5 (entget (car s)))))
       (princ "\nОбразец запомнен в чертеже.") (car s)))
)

;; ввод высоты: число с клавиатуры; щелчок мыши, Enter или правая кнопка — принять предложенное
(defun aku:ask-h (cur / v)
  (initget 128)
  (setq v (vl-catch-all-apply 'getpoint (list (strcat "\nВысота установки, мм <" cur "> (щелчок — принять): "))))
  (cond
    ((vl-catch-all-error-p v) nil)
    ((null v) cur)
    ((= (type v) 'STR) (if (= (vl-string-trim " " v) "") cur (vl-string-trim " " v)))
    (T cur))
)

(defun aku:hleader-loop ( / go s e o k mem g p1 p2 cur v ml sm ce)
  (regapp "AKUHGT")
  (if (and (not (aku:sample-get)) (/= (vlax-ldata-get "AKUGO" "MLSAMPLE") ""))
    (aku:sample-pick))
  (setq sm (aku:sample-get) go T)
  (while go
    (setq s (vl-catch-all-apply 'entsel (list "\nВыноска высоты — выберите УГО <Enter — выход>: ")))
    (cond
      ((or (null s) (vl-catch-all-error-p s)) (setq go nil))
      ((not (and (= (cdr (assoc 0 (entget (car s)))) "INSERT") (aku:rec (car s))))
       (princ "\nЭто не УГО AKU_*."))
      (T
       (setq e (car s) o (vlax-ename->vla-object e)
             mem (aku:frame-of e) k (aku:hkey e)
             g (aku:grp-geom mem)
             p1 (aku:gpt g (/ (+ (nth 3 g) (nth 4 g)) 2.0) (+ (nth 5 g) 6.0))
             cur (cond ((/= (aku:hnum o) "") (aku:hnum o)) (*aku:hgt*)))
       (princ (strcat "\nРамка: " (itoa (apply '+ (mapcar 'caddr mem))) " пост(а)."))
       (setq p2 (vl-catch-all-apply 'getpoint (list (trans p1 0 1) "\nТочка текста выноски: ")))
       (if (and p2 (not (vl-catch-all-error-p p2)))
         (progn
           (setq v (aku:ask-h cur))
           (if v
             (progn
               (vla-startundomark (aku:doc))
               (foreach x (aku:hleaders k) (entdel x))
               (setq ml (aku:mleader p1 (trans p2 1 0) (strcat "h=" v) (vla-get-layer o) (not sm)))
               (if sm
                 (progn
                   (setq ce (getvar "CMDECHO")) (setvar "CMDECHO" 0)
                   (command "_.MATCHPROP" sm (vlax-vla-object->ename ml) "")
                   (setvar "CMDECHO" ce)))
               (entmod (append (entget (vlax-vla-object->ename ml))
                               (list (list -3 (list "AKUHGT" (cons 1000 k))))))
               (foreach x mem (aku:set-h (vlax-ename->vla-object (car x)) v))
               (setq *aku:hgt* v)
               (vla-endundomark (aku:doc))))))))
  )
)

;; высоты установки: выноска / показать / скрыть / задать
(defun c:AKHGT ( / kw v ss i o n)
  (aku:load-settings)
  (initget "Выноска Образец Показать Скрыть Задать")
  (setq kw (cond ((getkword "\nВысоты УГО [Выноска/Образец/Показать/Скрыть/Задать] <Выноска>: ")) ("Выноска")))
  (cond
    ((= kw "Выноска") (aku:hleader-loop))
    ((= kw "Образец") (aku:sample-pick))
    (T
    (progn
      (if (= kw "Задать")
        (setq v (vl-string-trim " " (getstring "\nВысота установки, мм (Enter — очистить): "))))
      (princ "\nВыберите УГО: ")
      (setq n 0)
      (if (setq ss (ssget '((0 . "INSERT") (2 . "AKU_*"))))
        (progn
          (vla-startundomark (aku:doc))
          (repeat (setq i (sslength ss))
            (setq o (vlax-ename->vla-object (ssname ss (setq i (1- i)))))
            (if (= kw "Скрыть")
              (foreach x (aku:hleaders (aku:hkey (vlax-vla-object->ename o))) (entdel x)))
            (foreach a (aku:atts o)
              (if (= (strcase (vla-get-tagstring a)) "H")
                (progn
                  (setq n (1+ n))
                  (cond
                    ((= kw "Показать")
                     (vla-put-invisible a :vlax-false)
                     (vla-put-height a (distof *aku:txt*))
                     (aku:att-upright a))
                    ((= kw "Скрыть") (vla-put-invisible a :vlax-true))
                    ((= kw "Задать")
                     (vla-put-textstring a (if (= v "") "" (strcat "h=" v)))
                     ;; текст выносок этого УГО тоже обновить
                     (foreach x (aku:hleaders (aku:hkey (vlax-vla-object->ename o)))
                       (if (/= v "") (vla-put-textstring (vlax-ename->vla-object x) (strcat "h=" v)))))
                  )))))
          (vla-endundomark (aku:doc))
          (princ (strcat "\n" kw ": " (itoa n) " УГО.")))))))
  (princ)
)

(defun c:AKUR ()
  (aku:load-settings)
  (aku:place-loop (nth *aku:idx* *aku:lib*))
  (if (= *aku:frs* "1") (aku:frames-apply))
  (princ)
)

(princ (strcat "\nak_ugo v" *aku:ver* " загружен: AKUGO — окно, AKUR — повтор, AKHGT — высоты, AKFRAME — рамки, AKCOUNT — подсчёт."))
(princ)
