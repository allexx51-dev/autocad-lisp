;;; =====================================================================
;;; AK_PLAN.LSP  v1.11 (21.11.2026)
;;; Стены, проёмы, двери, окна в 2D для AutoCAD / AutoCAD Electrical
;;;
;;; Команды:
;;;   AKPLAN  (AK)   - диалоговое окно: параметры + кнопки Стена/Дверь/Окно/Проём
;;;   AKWALL  (AKW)  - стена заданной толщины по точкам
;;;   AKDOOR  (AKD)  - дверь в стену (1 или 2 створки), с вырезом проёма
;;;   AKWIN   (AKO)  - окно в стену: рама, стекло, подоконник
;;;   AKPROEM (AKP)  - пустой проём (арка, проход)
;;;   AKSET          - параметры: толщина полотна, глубина рамы, вынос подоконника
;;;   AKCROSS        - очистить пересечения стен во всём чертеже
;;;
;;; Единицы - мм. Точки вводятся в любой ПСК (UCS), строится в МСК (WCS), Z = 0.
;;; Грани стен - LINE или LWPOLYLINE (свои или чужие, любой слой).
;;; Слои создаются сами: A-WALL (0.50), A-WALL-AXIS (ось, CENTER, не печатается),
;;; A-DOOR (0.25), A-WIND (0.18).
;;; =====================================================================

(vl-load-com)
(setq *ak:doc* (vla-get-ActiveDocument (vlax-get-acad-object)))

;;; ---------- настройки (хранятся в реестре профиля) ----------
(defun ak:getcfg (key def / v)
  (setq v (getenv (strcat "AKPLAN_" key)))
  (if (and v (/= v "")) (atof v) def)
)
(defun ak:setcfg (key val) (setenv (strcat "AKPLAN_" key) (rtos val 2 4)) val)

(setq *ak:tw* (ak:getcfg "TW" 250.0)   ; толщина стены
      *ak:dw* (ak:getcfg "DW" 900.0)   ; ширина двери
      *ak:ww* (ak:getcfg "WW" 1200.0)  ; ширина окна
      *ak:pw* (ak:getcfg "PW" 900.0)   ; ширина проёма
      *ak:tl* (ak:getcfg "TL" 40.0)    ; толщина дверного полотна
      *ak:fd* (ak:getcfg "FD" 70.0)    ; глубина оконной рамы
      *ak:so* (ak:getcfg "SO" 50.0)    ; вынос подоконника от грани
)
(defun ak:getstr (key def ok / v)
  (setq v (getenv (strcat "AKPLAN_" key)))
  (if (member v ok) v def)
)
(defun ak:setstr (key v) (setenv (strcat "AKPLAN_" key) v) v)

(setq *ak:al*  (ak:getstr "AL" "A" '("A" "L" "R"))   ; привязка стены
      *ak:nl*  (ak:getstr "NL" "1" '("1" "2"))       ; створок
      *ak:sl*  (ak:getstr "SL" "1" '("0" "1"))       ; подоконник в окне
      *ak:rep* (ak:getstr "REP" "1" '("0" "1"))      ; возврат в диалог
      *ak:da*  (ak:getstr "DA" "30" '("30" "45" "90"))  ; угол открывания двери
)

;;; ---------- служебное ----------
(defun ak:err (msg)
  (if (not (wcmatch msg "*cancel*,*Cancel*,*CANCEL*,*quit*,*exit*,*отмен*,*Отмен*,*ОТМЕН*"))
    (princ (strcat "\nОшибка: " msg))
  )
  (redraw)
  (vla-EndUndoMark *ak:doc*)
  (princ)
)
(defun ak:begin () (vla-StartUndoMark *ak:doc*))
(defun ak:end () (vla-EndUndoMark *ak:doc*))

;;; ---------- векторы ----------
(defun ak:3d (p) (list (float (car p)) (float (cadr p)) 0.0))
;; ввод пользователя идёт в ПСК (UCS), геометрия строится в МСК (WCS)
(defun ak:w (p) (if p (ak:3d (trans p 1 0))))      ; ПСК -> МСК
(defun ak:u (p) (trans p 0 1))                      ; МСК -> ПСК
(defun ak:v+ (a b) (mapcar '+ a b))
(defun ak:v- (a b) (mapcar '- a b))
(defun ak:v* (a k) (mapcar '(lambda (x) (* x k)) a))
(defun ak:dot (a b) (apply '+ (mapcar '* a b)))
(defun ak:len (a) (sqrt (ak:dot a a)))
(defun ak:unit (a / l)
  (setq l (ak:len a))
  (if (> l 1e-9) (ak:v* a (/ 1.0 l)))
)
(defun ak:mid (a b) (ak:v* (ak:v+ a b) 0.5))
(defun ak:crossz (a b) (- (* (car a) (cadr b)) (* (cadr a) (car b))))
(defun ak:tan (x) (/ (sin x) (cos x)))

;;; ---------- создание объектов ----------
(defun ak:layer (name col lw)
  (if (not (tblsearch "LAYER" name))
    (entmake (list '(0 . "LAYER") '(100 . "AcDbSymbolTableRecord")
                   '(100 . "AcDbLayerTableRecord") (cons 2 name) '(70 . 0)
                   (cons 62 col) '(6 . "Continuous") (cons 370 lw)))
  )
  name
)

;; свойства объекта для переноса на куски: слой, тип линии, цвет, вес, масштаб типа
(defun ak:props (e / ed r)
  (setq ed (entget e))
  (foreach g '(8 6 62 370 48)
    (if (assoc g ed) (setq r (cons (assoc g ed) r)))
  )
  (reverse r)
)

(defun ak:mkline (p q props)
  (if (entmake (append '((0 . "LINE")) props (list (cons 10 p) (cons 11 q))))
    (entlast)
  )
)

;; vlist: список (точка . bulge)
(defun ak:pline (vlist closed props)
  (if (entmake
    (append
      '((0 . "LWPOLYLINE") (100 . "AcDbEntity"))
      props
      (list '(100 . "AcDbPolyline") (cons 90 (length vlist)) (cons 70 (if closed 1 0)))
      (apply 'append
        (mapcar '(lambda (v) (list (list 10 (car (car v)) (cadr (car v))) (cons 42 (cdr v))))
                vlist))
    )
  )
    (entlast)
  )
)

(defun ak:arc (c r a1 a2 lay)
  (entmake (list '(0 . "ARC") (cons 8 lay) (cons 10 c) (cons 40 r) (cons 50 a1) (cons 51 a2)))
)

;;; ---------- разрез грани ----------
(defun ak:bulges (e)
  (mapcar 'cdr (vl-remove-if-not '(lambda (g) (= (car g) 42)) (entget e)))
)

(defun ak:ptpar (e u / ep)
  (setq ep (vlax-curve-getEndParam e))
  (if (> u (+ ep 1e-9)) (setq u (- u ep)))
  (ak:3d (vlax-curve-getPointAtParam e u))
)

;; вершины полилинии от параметра ua до ub (ub может быть > EndParam для замкнутой)
(defun ak:sub (e ua ub / bl n u nxt k b frac res)
  (setq bl (ak:bulges e) n (length bl) u ua)
  (while (< u (- ub 1e-9))
    (setq k    (fix u)
          nxt  (min (1+ k) ub)
          frac (- nxt u)
          b    (nth (rem k n) bl)
    )
    (if (> frac 1e-6)
      (setq res (cons (cons (ak:ptpar e u)
                            (if (equal b 0.0 1e-12) 0.0 (ak:tan (* (atan b) frac))))
                      res))
    )
    (setq u nxt)
  )
  (reverse (cons (cons (ak:ptpar e ub) 0.0) res))
)

;; вырезать из e участок p..q; pm - точка внутри выреза
;; возвращает список новых кусков (или T, если кусков нет); nil - тип не поддержан
(defun ak:cut (e p q pm / typ props ua ub um ep s en new)
  (setq typ   (cdr (assoc 0 (entget e)))
        props (ak:props e)
        ua    (vlax-curve-getParamAtPoint e (vlax-curve-getClosestPointTo e p))
        ub    (vlax-curve-getParamAtPoint e (vlax-curve-getClosestPointTo e q))
        ep    (vlax-curve-getEndParam e)
  )
  (if (> ua ub) (setq um ua ua ub ub um))
  (cond
    ((= typ "LINE")
     (setq s (vlax-curve-getStartPoint e) en (vlax-curve-getEndPoint e))
     (if (> ua 1e-6) (setq new (cons (ak:mkline s (vlax-curve-getPointAtParam e ua) props) new)))
     (if (< ub (- ep 1e-6)) (setq new (cons (ak:mkline (vlax-curve-getPointAtParam e ub) en props) new)))
     (entdel e)
     (cond ((vl-remove nil new)) (T))
    )
    ((= typ "LWPOLYLINE")
     (if (= 1 (logand 1 (cdr (assoc 70 (entget e)))))
       (progn                                   ; замкнутая -> одна разомкнутая
         (setq um (vlax-curve-getParamAtPoint e (vlax-curve-getClosestPointTo e pm)))
         (setq new (list (if (and (> um ua) (< um ub))
                           (ak:pline (ak:sub e ub (+ ua ep)) nil props)
                           (ak:pline (ak:sub e ua ub) nil props))))
       )
       (progn                                   ; разомкнутая -> до двух кусков
         (if (> ua 1e-6) (setq new (cons (ak:pline (ak:sub e 0 ua) nil props) new)))
         (if (< ub (- ep 1e-6)) (setq new (cons (ak:pline (ak:sub e ub ep) nil props) new)))
       )
     )
     (entdel e)
     (cond ((vl-remove nil new)) (T))
    )
  )
)

;;; ---------- поиск граней ----------
(defun ak:near (p r flt / ss i res)
  (setq p  (ak:u p)
        ss (ssget "_C" (ak:v- p (list r r 0.0)) (ak:v+ p (list r r 0.0)) flt))
  (if ss
    (repeat (setq i (sslength ss))
      (setq res (cons (ssname ss (setq i (1- i))) res))
    )
  )
  res
)

;; направление грани e в точке A в сторону подсказки h
(defun ak:tdir (e A h / q d par)
  (setq q (ak:3d (vlax-curve-getClosestPointTo e (ak:v+ A (ak:v* h 10.0))))
        d (ak:v- q A))
  (if (> (ak:len d) 1e-3)
    (ak:unit d)
    (progn
      (setq par (vlax-curve-getParamAtPoint e (vlax-curve-getClosestPointTo e A)))
      (if par (ak:unit (ak:3d (vlax-curve-getFirstDeriv e par))))
    )
  )
)

;; допуск попадания: 10 пикселей экрана в единицах чертежа
(defun ak:pxtol ()
  (* 10.0 (/ (getvar "VIEWSIZE") (cadr (getvar "SCREENSIZE"))))
)

;; что лежит рядом с точкой (для сообщения об ошибке)
(defun ak:whatnear (p r / ss i res typ)
  (setq p (ak:u p))
  (if (setq ss (ssget "_C" (ak:v- p (list r r 0.0)) (ak:v+ p (list r r 0.0))))
    (repeat (setq i (sslength ss))
      (setq typ (cdr (assoc 0 (entget (ssname ss (setq i (1- i)))))))
      (if (not (member typ res)) (setq res (cons typ res)))
    )
  )
  res
)

;; грань у точки A (в пределах допуска), лучше всего совпадающая с направлением h
;; грань у точки A (в пределах допуска): ближайшая, при равенстве - лучше совпадающая с h
;; оси стен (слой A-WALL-AXIS) не считаются гранями
(defun ak:face1 (A h / best bd bs d s c tol)
  (setq tol (ak:pxtol))
  (foreach e (ak:near A tol '((0 . "LINE,LWPOLYLINE") (-4 . "<NOT") (8 . "A-WALL-AXIS") (-4 . "NOT>")))
    (setq d (distance (ak:3d (vlax-curve-getClosestPointTo e A)) A))
    (if (and (< d tol) (setq c (ak:tdir e A h)))
      (progn
        (setq s (abs (ak:dot c h)))
        (if (or (null bd) (< d (- bd 1e-3)) (and (equal d bd 1e-3) (> s bs)))
          (setq bd d bs s best e)
        )
      )
    )
  )
  best
)

;; ближайшая параллельная грань того же слоя (вторая сторона стены), до 1200 мм
(defun ak:face2 (f1 A B tv / lay best bd qa qb v d)
  (setq lay (cdr (assoc 8 (entget f1))))
  (foreach e (ak:near A 1200.0 (list '(0 . "LINE,LWPOLYLINE") (cons 8 lay)))
    (if (not (eq e f1))
      (progn
        (setq qa (ak:3d (vlax-curve-getClosestPointTo e A))
              qb (ak:3d (vlax-curve-getClosestPointTo e B))
              v  (ak:v- qa A)
              d  (ak:len v))
        (if (and (> d 1.0) (< d 1200.0)
                 (< (abs (ak:dot (ak:unit v) tv)) 0.02)
                 (equal (distance qb B) d 1.0)
                 (or (null bd) (< d bd)))
          (setq bd d best e)
        )
      )
    )
  )
  best
)

;;; ---------- общий проём ----------
;; sym - символ ширины по умолчанию, key - ключ для реестра
;; возвращает (A B A2 B2 tv n Tw w) или nil
(defun ak:opening (sym key w0 / A w Pd h f1 tv B f2 A2 B2 Tw n props sel)
  (setq A (getpoint "\nНачало проёма на грани стены (можно _from от угла): "))
  (if A
    (progn
      (setq A (ak:w A))
      (if w0
        (setq w w0)
        (progn
          (initget 6)
          (setq w (getdist (ak:u A) (strcat "\nШирина проёма <" (rtos (eval sym) 2 0) ">: ")))
          (if w (set sym (ak:setcfg key w)) (setq w (eval sym)))
        )
      )
      (setq Pd (ak:w (getpoint (ak:u A) "\nНаправление проёма вдоль стены: ")))
    )
  )
  (cond
    ((not (and A Pd)) nil)
    ((not (setq h (ak:unit (ak:v- Pd A))))
     (princ "\nНаправление не задано.") nil)
    ((not (setq f1 (ak:face1 A h)))
     (princ "\nВ этой точке нет грани стены (LINE / LWPOLYLINE).")
     (if (setq sel (ak:whatnear A (ak:pxtol)))
       (princ (strcat "\nРядом есть: "
                      (apply 'strcat (mapcar '(lambda (x) (strcat x " ")) sel))
                      "- такие объекты не режутся (блок/MLINE/штриховку нужно расчленить)."))
       (princ "\nРядом с точкой вообще нет объектов: щёлкни по самой линии грани.")
     )
     nil)
    (T
     (setq A  (ak:3d (vlax-curve-getClosestPointTo f1 A))
           tv (cond ((ak:tdir f1 A h)) (h)))
     (if (< (ak:dot tv h) 0) (setq tv (ak:v* tv -1.0)))
     (setq B (ak:v+ A (ak:v* tv w)))
     (if (> (distance (ak:3d (vlax-curve-getClosestPointTo f1 B)) B) 0.5)
       (progn (princ "\nПроём выходит за пределы грани (угол или конец линии).") nil)
       (progn
         (setq f2 (ak:face2 f1 A B tv))
         (if (not f2)
           (progn
             (princ "\nВторая грань не найдена автоматически.")
             (if (setq sel (entsel "\nУкажи вторую грань стены: ")) (setq f2 (car sel)))
           )
         )
         (cond
           ((or (not f2) (not (member (cdr (assoc 0 (entget f2))) '("LINE" "LWPOLYLINE"))))
            (princ "\nВторая грань должна быть LINE или LWPOLYLINE.") nil)
           ((eq f1 f2)
            (princ "\nОбе грани - одна замкнутая полилиния. Разбей её (_EXPLODE) или нарисуй стену через AKWALL.") nil)
           (T
            (setq A2    (ak:3d (vlax-curve-getClosestPointTo f2 A))
                  B2    (ak:3d (vlax-curve-getClosestPointTo f2 B))
                  Tw    (distance A A2)
                  n     (ak:unit (ak:v- A2 A))
                  props (ak:props f1))
            (if (or (< Tw 1.0) (not (equal (distance B B2) Tw 1.0)))
              (progn (princ "\nГрани не параллельны на участке проёма.") nil)
              (progn
                (ak:cut f1 A B (ak:mid A B))
                (ak:cut f2 A2 B2 (ak:mid A2 B2))
                (ak:mkline A A2 props)          ; откосы
                (ak:mkline B B2 props)
                (list A B A2 B2 tv n Tw w)
              )
            )
           )
         )
       )
     )
    )
  )
)

;;; ---------- стена ----------
;; из списка объектов Offset оставить самый длинный, остальные удалить
(defun ak:keepbest (r / best bl l)
  (foreach o r
    (setq l (vlax-curve-getDistAtParam o (vlax-curve-getEndParam o)))
    (if (or (null bl) (> l bl)) (setq bl l best o))
  )
  (foreach o r (if (not (eq o best)) (vla-Delete o)))
  best
)

;; подобие на d в сторону side (1 - влево, -1 - вправо по ходу первого участка)
(defun ak:offside (obj d side / p0 p1 pm r o q e)
  (setq p0 (vlax-curve-getStartPoint obj)
        p1 (vlax-curve-getPointAtParam obj 1.0)
        pm (ak:mid p0 p1)
        r  (vl-catch-all-apply 'vlax-invoke (list obj 'Offset d)))
  (if (or (vl-catch-all-error-p r) (null r)) (setq r nil))
  (if r
    (progn
      (setq o (ak:keepbest r)
            q (vlax-curve-getClosestPointTo o pm))
      (if (/= (> (ak:crossz (ak:v- p1 p0) (ak:v- q pm)) 0) (= side 1))
        (progn
          (vla-Delete o)
          (setq o nil
                r (vl-catch-all-apply 'vlax-invoke (list obj 'Offset (- d))))
          (if (and (not (vl-catch-all-error-p r)) r) (setq o (ak:keepbest r)))
        )
      )
      (if o (setq e (vlax-vla-object->ename o)))
    )
  )
  e
)

;; очистка контура: убрать совпадающие точки, точки на прямой и «возвраты»
;; (когда путь идёт назад по своему же участку - например, замыкание через лишнюю точку)
(defun ak:clean (pts closed / ch res n i a b c u1 u2 cr dt)
  (setq ch T)
  (while (and ch (> (length pts) (if closed 3 2)))
    (setq ch nil n (length pts) i 0 res nil)
    (while (< i n)
      (setq b (nth i pts))
      (if (and (not ch) (or closed (and (> i 0) (< i (1- n)))))
        (progn
          (setq a  (nth (rem (+ i n -1) n) pts)
                c  (nth (rem (1+ i) n) pts)
                u1 (ak:unit (ak:v- b a))
                u2 (ak:unit (ak:v- c b)))
          (if u1 (setq cr (abs (ak:crossz u1 u2)) dt (ak:dot u1 u2)))
          (if (or (null u1) (null u2)
                  (and (> dt 0) (< cr 0.0175))           ; на прямой (< 1°)
                  (and (< dt 0) (< cr 0.17)))            ; возврат назад (< 10°)
            (setq ch T)                                   ; точку b выбросить
            (setq res (cons b res))
          )
        )
        (setq res (cons b res))
      )
      (setq i (1+ i))
    )
    (setq pts (reverse res))
  )
  pts
)

;; проекция точки p на отрезок a-b: (точка параметр_мм длина) 
(defun ak:proj (p a b / u l s)
  (setq u (ak:unit (ak:v- b a)) l (distance a b))
  (if u
    (progn
      (setq s (ak:dot (ak:v- p a) u))
      (list (ak:v+ a (ak:v* u s)) s l)
    )
  )
)

;; Т-образное замыкание на свой первый участок.
;; pts - P0..Pk. Если последняя точка (или возврат в P0 через неё) лежит на участке P0-P1,
;; возвращает (кольцо отросток): кольцо (T P1 .. Pk-1), отросток (P0 T). Иначе nil.
;; Т-замыкание на свой первый участок: если последняя точка лежит на участке P0-P1
;; (строго внутри), возвращает её проекцию на этот участок, иначе nil
;; Т-замыкание: если последняя точка лежит у первого участка P0-P1 (в пределах tol),
;; возвращает (проекция параметр_мм длина_участка), иначе nil
(defun ak:selft (pts tol / pr)
  (if (>= (length pts) 4)
    (progn
      (setq pr (ak:proj (last pts) (car pts) (cadr pts)))
      (if (and pr
               (< (distance (last pts) (car pr)) tol)
               (> (cadr pr) -1.0) (< (cadr pr) (- (caddr pr) 1.0)))
        pr
      )
    )
  )
)

;; вершина k LWPOLYLINE (k = -1 - последняя, -2 - предпоследняя)
(defun ak:vtx (e k / ep)
  (setq ep (vlax-curve-getEndParam e))
  (ak:3d (vlax-curve-getPointAtParam e (if (< k 0) (+ ep 1 k) k)))
)

;; отрезки LINE / LWPOLYLINE (только прямые участки), с учётом замкнутости
(defun ak:segs (e / ed pts)
  (setq ed (entget e))
  (if (= (cdr (assoc 0 ed)) "LINE")
    (list (list (ak:3d (cdr (assoc 10 ed))) (ak:3d (cdr (assoc 11 ed)))))
    (progn
      (setq pts (mapcar '(lambda (g) (ak:3d (cdr g)))
                        (vl-remove-if-not '(lambda (g) (= (car g) 10)) ed)))
      (if (= 1 (logand 1 (cdr (assoc 70 ed)))) (setq pts (append pts (list (car pts)))))
      (mapcar 'list pts (cdr pts))
    )
  )
)

;; первое пересечение луча a->b (продлённого за b) с отрезками граней faces,
;; не параллельными лучу: (точка грань) или nil
(defun ak:firsthit (a b faces / u far best bd p su)
  (setq u   (ak:unit (ak:v- b a))
        far (ak:v+ b (ak:v* u 2000.0)))
  (foreach f faces
    (foreach sg (ak:segs f)
      (setq su (ak:unit (ak:v- (cadr sg) (car sg))))
      (if (and su (> (abs (ak:crossz su u)) 0.01)
               (setq p (inters a far (car sg) (cadr sg) T)))
        (progn
          (setq p (ak:3d p))
          (if (and (> (distance a p) 1e-3) (or (null bd) (< (distance a p) bd)))
            (setq bd (distance a p) best (list p f))
          )
        )
      )
    )
  )
  best
)

;; Т-замыкание: отросток sw = (P0 -> T) примыкает к кольцу rw в точке Т.
;; Грани отростка доводятся до первой встреченной грани кольца, она разрезается,
;; торец отростка у Т удаляется. Чистая геометрия, без выбора объектов.
(defun ak:stubjoin (sw rw / faces hits ok h)
  (setq faces (vl-remove nil (list (nth 0 rw) (nth 1 rw))) ok T)
  (foreach st (list (nth 0 sw) (nth 1 sw))
    (if (and ok st (setq h (ak:firsthit (ak:vtx st 0) (ak:vtx st -1) faces)))
      (setq hits (cons (cons st h) hits))
      (setq ok nil)
    )
  )
  (if (and ok (= 2 (length hits)) (eq (caddr (car hits)) (caddr (cadr hits))))
    (progn
      (ak:cut (caddr (car hits)) (cadr (car hits)) (cadr (cadr hits))
              (ak:mid (cadr (car hits)) (cadr (cadr hits))))
      (foreach x hits (ak:setvtx (car x) 'end (cadr x)))
      (if (nth 3 sw) (entdel (nth 3 sw)))
      (princ "\nТ-замыкание выполнено.")
      T
    )
    (progn (princ "\nТ-замыкание: не удалось рассчитать примыкание, отросток оставлен с торцом.") nil)
  )
)

;; заменить первую ('start) или последнюю ('end) вершину LWPOLYLINE
(defun ak:setvtx (e which pt / ed n k res)
  (setq ed (entget e) n 0 k 0)
  (foreach g ed (if (= (car g) 10) (setq n (1+ n))))
  (foreach g ed
    (if (= (car g) 10)
      (progn
        (setq k (1+ k))
        (if (or (and (= which 'start) (= k 1)) (and (= which 'end) (= k n)))
          (setq g (list 10 (car pt) (cadr pt)))
        )
      )
    )
    (setq res (cons g res))
  )
  (entmod (reverse res))
  (entupd e)
)

;; пересечения отрезка r-q с объектом e: список точек
;; пересечения отрезка r-q с объектом e: список точек; точки, где e идёт параллельно
;; отрезку (наложение), отбрасываются
(defun ak:isect (r q e / tmp lst res p dv u)
  (setq u   (ak:unit (ak:v- q r))
        tmp (ak:mkline r q '((8 . "0"))))
  (if tmp
    (progn
      (setq lst (vl-catch-all-apply 'vlax-invoke
                  (list (vlax-ename->vla-object tmp) 'IntersectWith (vlax-ename->vla-object e) 0)))
      (entdel tmp)
      (if (and lst (not (vl-catch-all-error-p lst)))
        (while lst
          (setq p   (ak:3d (list (car lst) (cadr lst)))
                lst (cdddr lst)
                dv  (vl-catch-all-apply 'vlax-curve-getFirstDeriv
                      (list e (vlax-curve-getParamAtPoint e (vlax-curve-getClosestPointTo e p)))))
          (if (or (vl-catch-all-error-p dv) (null dv) (null (ak:unit (ak:3d dv)))
                  (> (abs (ak:crossz (ak:unit (ak:3d dv)) u)) 0.05))
            (setq res (cons p res))
          )
        )
      )
    )
  )
  res
)

;; Т-примыкание конца стены w = (e1 e2 c1 c2 ax) к оси другой стены.
;; which: 'start / 'end. Грани w обрезаются по ближней грани стены-хозяина,
;; ближняя грань хозяина разрезается, торец w удаляется.
;; Т-примыкание конца стены w = (e1 e2 торец1 торец2 ось) к другой стене.
;; which: 'start / 'end; self: T - примыкание к своему первому участку;
;; ext: насколько конец стены укорочен до примыкания (ось потом удлиняется обратно).
;; Грани w доводятся до ближней грани стены-хозяина, она разрезается, торец удаляется.
(defun ak:tjoin (w which lay self ext / e1 e2 cap ax tp own excl host q r qx ip hf pts ok d
                 pieces pc)
  (setq e1 (nth 0 w) e2 (nth 1 w) ax (nth 4 w)
        cap (if (= which 'start) (nth 2 w) (nth 3 w))
        own (vl-remove nil w)
        excl (if self (vl-remove nil (list (nth 2 w) (nth 3 w))) own))
  (if (and e1 e2 ax)
    (progn
      (setq tp (ak:3d (if (= which 'start) (vlax-curve-getStartPoint ax) (vlax-curve-getEndPoint ax))))
      (if self
        (setq host ax)
        (foreach e (ak:near tp 5.0 '((0 . "LINE,LWPOLYLINE") (8 . "A-WALL-AXIS")))
          (if (and (not (member e own))
                   (< (distance (ak:3d (vlax-curve-getClosestPointTo e tp)) tp) 1.0))
            (setq host e)
          )
        )
      )
      (if host
        (progn
          (setq ok T)
          (foreach e (list e1 e2)
            (if ok
              (progn
                (setq q  (ak:3d (if (= which 'start) (vlax-curve-getStartPoint e) (vlax-curve-getEndPoint e)))
                      r  (ak:3d (vlax-curve-getPointAtParam e
                                  (if (= which 'start) 1.0 (1- (vlax-curve-getEndParam e)))))
                      qx (ak:v+ q (ak:v* (ak:unit (ak:v- q r)) (+ ext 1200.0)))
                      ip nil hf nil)
                ;; первое по ходу от r пересечение с гранями (кроме своих торцов)
                (foreach c (ak:near tp (+ ext 1200.0) (list '(0 . "LINE,LWPOLYLINE") (cons 8 lay)))
                  (if (not (member c excl))
                    (foreach is (ak:isect r qx c)
                      (if (and (> (distance is r) 1e-3)
                               (or (null ip) (< (distance is r) (distance ip r))))
                        (setq ip is hf c)
                      )
                    )
                  )
                )
                (if ip (setq pts (cons (list e ip hf q) pts)) (setq ok nil))
              )
            )
          )
          (if (and ok (= 2 (length pts)) (eq (caddr (car pts)) (caddr (cadr pts))))
            (progn
              (setq hf     (caddr (car pts))
                    pieces (ak:cut hf (cadr (car pts)) (cadr (cadr pts))
                                   (ak:mid (cadr (car pts)) (cadr (cadr pts)))))
              (foreach x pts
                (if (eq (car x) hf)
                  ;; грань сама была разрезана - конец ищем среди новых кусков
                  (if (listp pieces)
                    (foreach pc pieces
                      (if (< (distance (ak:3d (if (= which 'start) (vlax-curve-getStartPoint pc)
                                                                  (vlax-curve-getEndPoint pc)))
                                       (nth 3 x)) 1e-3)
                        (ak:setvtx pc which (cadr x))
                      )
                    )
                  )
                  (ak:setvtx (car x) which (cadr x))
                )
              )
              (if cap (entdel cap))
              (if (> ext 0)                            ; ось - обратно до точки примыкания
                (progn
                  (setq d (ak:unit (ak:v- tp (ak:3d (vlax-curve-getPointAtParam ax
                              (if (= which 'start) 1.0 (1- (vlax-curve-getEndParam ax))))))))
                  (ak:setvtx ax which (ak:v+ tp (ak:v* d ext)))
                )
              )
              (princ "\nТ-примыкание выполнено.")
            )
            (princ "\nТ-примыкание: ближняя грань стены не найдена, конец оставлен с торцом.")
          )
        )
      )
    )
  )
)

;; слой осей: серый, штрихпунктир CENTER, не печатается
(defun ak:axislayer ()
  (if (not (tblsearch "LAYER" "A-WALL-AXIS"))
    (progn
      (if (not (tblsearch "LTYPE" "CENTER"))
        (vl-catch-all-apply 'vla-load
          (list (vla-get-Linetypes *ak:doc*) "CENTER"
                (if (findfile "acadiso.lin") "acadiso.lin" "acad.lin")))
      )
      (entmake (list '(0 . "LAYER") '(100 . "AcDbSymbolTableRecord")
                     '(100 . "AcDbLayerTableRecord") '(2 . "A-WALL-AXIS") '(70 . 0) '(62 . 8)
                     (cons 6 (if (tblsearch "LTYPE" "CENTER") "CENTER" "Continuous"))
                     '(370 . 13) '(290 . 0)))
    )
  )
  "A-WALL-AXIS"
)

(defun ak:setlayer (e lay / ed)
  (setq ed (entget e))
  (entmod (subst (cons 8 lay) (assoc 8 ed) ed))
)

;; возвращает (e1 e2 торец_начала торец_конца ось)
(defun ak:mkwall (pts closed tw al lay alay / props ref obj e1 e2 ax c1 c2)
  (setq props (list (cons 8 lay))
        ref   (ak:pline (mapcar '(lambda (p) (cons p 0.0)) pts) closed props))
  (if (not ref)
    (progn (princ "\nНе создалась опорная полилиния стены.") (exit))
  )
  (setq obj (vlax-ename->vla-object ref))
  (cond
    ((= al "A")                                            ; указана ось
     (setq e1 (ak:offside obj (/ tw 2.0) 1)
           e2 (ak:offside obj (/ tw 2.0) -1)
           ax ref))
    ((= al "L")                                            ; указана левая грань, тело справа
     (setq e1 ref
           e2 (ak:offside obj tw -1)
           ax (ak:offside obj (/ tw 2.0) -1)))
    ((= al "R")                                            ; указана правая грань, тело слева
     (setq e1 ref
           e2 (ak:offside obj tw 1)
           ax (ak:offside obj (/ tw 2.0) 1)))
  )
  (if ax (ak:setlayer ax alay))                            ; ось остаётся для привязок
  (if (and e1 e2 (not closed))
    (setq c1 (ak:mkline (vlax-curve-getStartPoint e1) (vlax-curve-getStartPoint e2) props)
          c2 (ak:mkline (vlax-curve-getEndPoint e1) (vlax-curve-getEndPoint e2) props))
  )
  (if (and e1 e2)
    (princ (strcat "\nСтена: " (itoa (length pts)) " точ., толщина " (rtos tw 2 0)
                   (if closed ", замкнута" "")))
    (princ "\nНе удалось построить грани (Offset не сработал).")
  )
  (list e1 e2 c1 c2 ax)
)

(defun ak:preview (pts)
  (redraw)
  (mapcar '(lambda (a b) (grdraw (ak:u a) (ak:u b) 7 1)) pts (cdr pts))
)

;; стена с заданными толщиной и привязкой: запрашивает только точки
;; стена с заданными толщиной и привязкой: запрашивает только точки
;; по ходу рисуются настоящие отрезки оси - к ним работают привязки
;; щелчок в первую точку = замкнуть
(defun ak:wall-run (tw al / lay alay p pts segs closed run tp w tol pr rw sw)
  (setq lay  (ak:layer "A-WALL" 7 50)
        alay (ak:axislayer))
  (if (setq p (getpoint "\nПервая точка стены: "))
    (progn
      (setq pts (list (ak:w p)) run T)
      (while run
        (initget (if (> (length pts) 2) "C U" "U"))
        (setq p (vl-catch-all-apply 'getpoint
                  (list (ak:u (car pts))
                        (strcat "\nСледующая точка ["
                                (if (> (length pts) 2) "Замкнуть (C)/" "")
                                "Отменить (U)] <Enter/Esc - конец>: "))))
        (if (vl-catch-all-error-p p) (setq p nil))      ; Esc = конец, как в LINE
        (cond
          ((null p) (setq run nil))
          ((= p "C") (setq closed T run nil))
          ((= p "U")
           (if (cdr pts)
             (progn (entdel (car segs)) (setq segs (cdr segs) pts (cdr pts)))))
          ((listp p)
           (setq p (ak:w p))
           (cond
             ((< (distance p (car pts)) 1e-3) nil)        ; та же точка - пропуск
             ((and (> (length pts) 2) (< (distance p (last pts)) 0.5))
              (setq closed T run nil))                     ; вернулся в начало - замкнуть
             (T
              (setq segs (cons (ak:mkline (car pts) p (list (cons 8 alay))) segs)
                    pts  (cons p pts)))
           )
          )
        )
      )
      (foreach e segs (if e (entdel e)))
      (setq pts (reverse pts) tol (+ tw (ak:pxtol)))
      ;; конец рядом с началом (ближе толщины стены) - это замыкание
      (if (and (not closed) (> (length pts) 3) (< (distance (last pts) (car pts)) tol))
        (setq closed T pts (reverse (cdr (reverse pts))))
      )
      (setq pr (ak:selft pts tol))
      (if (and pr (< (cadr pr) (+ tw 1.0)))
        ;; Т у самого начала: отростка нет - обычное замыкание с началом в точке Т
        (setq closed T
              pts    (cons (car pr) (cdr (reverse (cdr (reverse pts)))))
              pr     nil)
      )
      (if pr
        (progn                                             ; Т-замыкание: кольцо + отросток
          (setq tp (car pr)
                rw (ak:mkwall (ak:clean (cons tp (cdr (reverse (cdr (reverse pts))))) T)
                              T tw al lay alay)
                sw (ak:mkwall (list (car pts) tp) nil tw al lay alay))
          (ak:stubjoin sw rw)
          (ak:crossclean (ak:wallbb (append rw sw)))
        )
        (progn
          (setq pts (ak:clean pts closed))
          (if (and closed (< (length pts) 3)) (setq closed nil))
          (if (cdr pts)
            (progn
              (setq w (ak:mkwall pts closed tw al lay alay))
              (if (not closed)                             ; концы на осях других стен
                (progn (ak:tjoin w 'start lay nil 0.0) (ak:tjoin w 'end lay nil 0.0))
              )
              (ak:crossclean (ak:wallbb w))                ; проход сквозь другие стены
            )
          )
        )
      )
    )
  )
)

(defun c:AKWALL (/ *error* tw k)
  (setq *error* ak:err)
  (ak:begin)
  (initget 6)
  (setq tw (getdist (strcat "\nТолщина стены <" (rtos *ak:tw* 2 0) ">: ")))
  (if tw (setq *ak:tw* (ak:setcfg "TW" tw)))
  (initget "A L R")
  (setq k (getkword (strcat "\nПривязка точек: по оси (A) / по левой грани (L) / по правой грани (R) <" *ak:al* ">: ")))
  (if k (setq *ak:al* (ak:setstr "AL" k)))
  (ak:wall-run *ak:tw* *ak:al*)
  (ak:end)
  (princ)
)

;;; ---------- очистка пересечений стен (крест, проход стены сквозь стену) ----------
(defun ak:bbox (e / mn mx r)
  (setq r (vl-catch-all-apply 'vla-GetBoundingBox (list (vlax-ename->vla-object e) 'mn 'mx)))
  (if (not (vl-catch-all-error-p r))
    (list (vlax-safearray->list mn) (vlax-safearray->list mx))
  )
)

(defun ak:bbunion (lst / mn mx b)
  (foreach e lst
    (if (and e (setq b (ak:bbox e)))
      (setq mn (if mn (mapcar 'min mn (car b)) (car b))
            mx (if mx (mapcar 'max mx (cadr b)) (cadr b)))
    )
  )
  (if mn (list mn mx))
)

;; объекты LINE/LWPOLYLINE слоя lay, габарит которых задевает bb (nil - все)
(defun ak:layents (lay bb / ss i e b res)
  (if (setq ss (ssget "_X" (list '(0 . "LINE,LWPOLYLINE") (cons 8 lay))))
    (repeat (setq i (sslength ss))
      (setq e (ssname ss (setq i (1- i))))
      (if (or (null bb)
              (and (setq b (ak:bbox e))
                   (<= (car (car b)) (car (cadr bb))) (>= (car (cadr b)) (car (car bb)))
                   (<= (cadr (car b)) (cadr (cadr bb))) (>= (cadr (cadr b)) (cadr (car bb)))))
        (setq res (cons e res))
      )
    )
  )
  res
)

;; пересечения f с g: список (точка направление_отрезка_g)
(defun ak:xsect (f g / p res)
  (foreach s1 (ak:segs f)
    (foreach s2 (ak:segs g)
      (if (setq p (inters (car s1) (cadr s1) (car s2) (cadr s2) T))
        (setq res (cons (list (ak:3d p) (ak:unit (ak:v- (cadr s2) (car s2)))) res))
      )
    )
  )
  res
)

(defun ak:par (u v) (and u v (< (abs (ak:crossz u v)) 0.01)))

;; участок грани f внутри тела другой стены: два соседних пересечения с параллельными
;; гранями, середина между ними - на оси той стены. Возвращает (pa pb pm) или nil
(defun ak:inside (f walls axes / hits a b da db pm q res dv fl)
  (setq fl (vlax-curve-getDistAtParam f (vlax-curve-getEndParam f)))
  (foreach g walls
    (if (not (eq g f))
      (foreach x (ak:xsect f g)
        (setq hits (cons (cons (vlax-curve-getDistAtPoint f (vlax-curve-getClosestPointTo f (car x))) x)
                         hits))
      )
    )
  )
  ;; точки на концах самой f не считаются (торец, примыкание)
  (setq hits (vl-sort (vl-remove-if '(lambda (h) (or (null (car h)) (< (car h) 0.01) (> (car h) (- fl 0.01))))
                                    hits)
                      '(lambda (h1 h2) (< (car h1) (car h2)))))
  (while (and (cdr hits) (not res))
    (setq a (car hits) b (cadr hits) da (car a) db (car b))
    (if (and (> (- db da) 1.0) (< (- db da) 3000.0) (ak:par (caddr a) (caddr b)))
      (progn
        (setq pm (ak:3d (vlax-curve-getPointAtDist f (/ (+ da db) 2.0))))
        (foreach ax axes
          (if (not res)
            (progn
              (setq q (vlax-curve-getClosestPointTo ax pm))
              (if (< (distance (ak:3d q) pm) 1.0)
                (progn
                  (setq dv (vl-catch-all-apply 'vlax-curve-getFirstDeriv
                             (list ax (vlax-curve-getParamAtPoint ax q))))
                  (if (and (not (vl-catch-all-error-p dv)) dv
                           (ak:par (ak:unit (ak:3d dv)) (caddr a)))
                    (setq res (list (cadr a) (cadr b) pm))
                  )
                )
              )
            )
          )
        )
      )
    )
    (setq hits (cdr hits))
  )
  res
)

;; вырезать из граней стен участки, лежащие внутри других стен (в пределах bb, nil - весь чертёж)
(defun ak:crossclean (bb / k done walls axes iv x)
  (setq k 0)
  (while (and (not done) (< k 200))
    (setq walls (ak:layents "A-WALL" bb)
          axes  (ak:layents "A-WALL-AXIS" bb)
          iv    nil)
    (foreach f walls
      (if (and (not iv) (setq x (ak:inside f walls axes))) (setq iv (cons f x)))
    )
    (if iv
      (progn (ak:cut (car iv) (nth 1 iv) (nth 2 iv) (nth 3 iv)) (setq k (1+ k)))
      (setq done T)
    )
  )
  (if (> k 0) (princ (strcat "\nПересечения стен: вырезано участков - " (itoa k))))
  k
)

(defun ak:wallbb (w / b d)
  (if (setq b (ak:bbunion w))
    (list (ak:v- (car b) '(100.0 100.0 0.0)) (ak:v+ (cadr b) '(100.0 100.0 0.0)))
  )
)

(defun c:AKCROSS (/ *error*)
  (setq *error* ak:err)
  (ak:begin)
  (if (= 0 (ak:crossclean nil)) (princ "\nПересечений стен для очистки нет."))
  (ak:end)
  (princ)
)

;;; ---------- дверь ----------
;; H - петля, E - направление на противоположный откос, m - сторона открывания
;; полотно повёрнуто на угол *ak:da* от закрытого положения
(defun ak:leaf (H E m len lay / v al dr pp p1 p2 p3 pe a1 a2 d)
  (setq v  (ak:unit (ak:v- E H))
        al (* pi (/ (atof *ak:da*) 180.0))
        dr (ak:v+ (ak:v* v (cos al)) (ak:v* m (sin al)))    ; вдоль полотна
        pp (ak:v- (ak:v* v (sin al)) (ak:v* m (cos al)))    ; толщина, к закрытой стороне
        p1 (ak:v+ H (ak:v* dr len))
        p2 (ak:v+ p1 (ak:v* pp *ak:tl*))
        p3 (ak:v+ H (ak:v* pp *ak:tl*))
        pe (ak:v+ H (ak:v* v len)))
  (ak:pline (list (cons H 0.0) (cons p1 0.0) (cons p2 0.0) (cons p3 0.0)) T (list (cons 8 lay)))
  (setq a1 (angle H p1)
        a2 (angle H pe)
        d  (rem (+ (- a2 a1) (* 4 pi)) (* 2 pi)))
  (if (< d pi) (ak:arc H len a1 a2 lay) (ak:arc H len a2 a1 lay))
)

;; w0 - ширина (nil = спросить), k - "1"/"2" створки (nil = спросить)
(defun ak:door-run (w0 k / lay o A B A2 B2 tv n Tw w P Cc pa pb m)
  (setq lay (ak:layer "A-DOOR" 3 25))
  (if (setq o (ak:opening '*ak:dw* "DW" w0))
    (progn
      (mapcar 'set '(A B A2 B2 tv n Tw w) o)
      (if (not k)
        (progn
          (initget "1 2")
          (setq k (cond ((getkword (strcat "\nСтворок [1/2] <" *ak:nl* ">: "))) (*ak:nl*)))
          (initget "30 45 90")
          (setq *ak:da* (ak:setstr "DA"
                          (cond ((getkword (strcat "\nУгол открывания [30/45/90] <" *ak:da* ">: ")))
                                (*ak:da*))))
        )
      )
      (setq P (ak:w (getpoint (ak:u (ak:mid A B)) "\nТочка в сторону открывания, ближе к петлям: ")))
      (if P
        (progn
          (setq Cc (ak:v+ (ak:mid A B) (ak:v* n (/ Tw 2.0))))
          (if (> (ak:dot (ak:v- P Cc) n) 0)
            (setq pa A2 pb B2 m n)
            (setq pa A pb B m (ak:v* n -1.0))
          )
          (if (= k "2")
            (progn
              (ak:leaf pa (ak:mid pa pb) m (/ w 2.0) lay)
              (ak:leaf pb (ak:mid pa pb) m (/ w 2.0) lay)
            )
            (if (< (ak:dot (ak:v- P Cc) tv) 0)
              (ak:leaf pa pb m w lay)
              (ak:leaf pb pa m w lay)
            )
          )
        )
        (princ "\nСторона не указана: проём вырезан без полотна.")
      )
    )
  )
)

(defun c:AKDOOR (/ *error*)
  (setq *error* ak:err)
  (ak:begin)
  (ak:door-run nil nil)
  (ak:end)
  (princ)
)

;;; ---------- окно ----------
;; w0 - ширина (nil = спросить); sill: nil = спросить (Enter - без), "1" = есть, "0" = нет
(defun ak:win-run (w0 sill / lay o A B A2 B2 tv n Tw w fd off q1 q2 q3 q4 hf P Cc e1 e2 s1 s2 m)
  (setq lay (ak:layer "A-WIND" 4 18))
  (if (setq o (ak:opening '*ak:ww* "WW" w0))
    (progn
      (mapcar 'set '(A B A2 B2 tv n Tw w) o)
      (setq fd  (min *ak:fd* Tw)
            off (/ (- Tw fd) 2.0)
            q1  (ak:v+ A (ak:v* n off))
            q2  (ak:v+ B (ak:v* n off))
            q3  (ak:v+ q2 (ak:v* n fd))
            q4  (ak:v+ q1 (ak:v* n fd))
            hf  (ak:v* n (/ fd 2.0)))
      ;; рама и стекло
      (ak:pline (list (cons q1 0.0) (cons q2 0.0) (cons q3 0.0) (cons q4 0.0)) T (list (cons 8 lay)))
      (ak:mkline (ak:v+ q1 hf) (ak:v+ q2 hf) (list (cons 8 lay)))
      ;; подоконник
      (setq P (if (/= sill "0")
                (ak:w (getpoint (ak:u (ak:mid A B))
                  (if (= sill "1")
                    "\nСторона помещения для подоконника: "
                    "\nСторона помещения для подоконника <Enter - без подоконника>: ")))))
      (if P
        (progn
          (setq Cc (ak:v+ (ak:mid A B) (ak:v* n (/ Tw 2.0))))
          (if (> (ak:dot (ak:v- P Cc) n) 0)
            (setq e1 q4 e2 q3 s1 A2 s2 B2 m n)
            (setq e1 q1 e2 q2 s1 A  s2 B  m (ak:v* n -1.0))
          )
          (ak:pline (list (cons e1 0.0) (cons e2 0.0)
                          (cons (ak:v+ s2 (ak:v* m *ak:so*)) 0.0)
                          (cons (ak:v+ s1 (ak:v* m *ak:so*)) 0.0))
                    T (list (cons 8 lay)))
        )
      )
    )
  )
)

(defun c:AKWIN (/ *error*)
  (setq *error* ak:err)
  (ak:begin)
  (ak:win-run nil nil)
  (ak:end)
  (princ)
)

;;; ---------- пустой проём ----------
(defun c:AKPROEM (/ *error*)
  (setq *error* ak:err)
  (ak:begin)
  (ak:opening '*ak:pw* "PW" nil)
  (ak:end)
  (princ)
)

;;; ---------- параметры (командная строка) ----------
(defun c:AKSET (/ v)
  (initget 6)
  (if (setq v (getdist (strcat "\nТолщина дверного полотна <" (rtos *ak:tl* 2 0) ">: ")))
    (setq *ak:tl* (ak:setcfg "TL" v)))
  (initget 6)
  (if (setq v (getdist (strcat "\nГлубина оконной рамы <" (rtos *ak:fd* 2 0) ">: ")))
    (setq *ak:fd* (ak:setcfg "FD" v)))
  (initget 6)
  (if (setq v (getdist (strcat "\nВынос подоконника от грани <" (rtos *ak:so* 2 0) ">: ")))
    (setq *ak:so* (ak:setcfg "SO" v)))
  (princ)
)

;;; ---------- диалоговое окно AKPLAN ----------
(defun ak:dcl-lines ()
  (list
    "akplan : dialog {"
    "  label = \"AK План: стены, двери, окна\";"
    "  : row {"
    "    : boxed_column {"
    "      label = \"Стена\";"
    "      : edit_box { key = \"tw\"; label = \"Толщина, мм\"; edit_width = 7; }"
    "      : radio_column {"
    "        key = \"al\";"
    "        : radio_button { key = \"A\"; label = \"по оси\"; }"
    "        : radio_button { key = \"L\"; label = \"по левой грани\"; }"
    "        : radio_button { key = \"R\"; label = \"по правой грани\"; }"
    "      }"
    "      : spacer { height = 0.5; }"
    "      : button { key = \"bwall\"; label = \"Стена\"; }"
    "    }"
    "    : boxed_column {"
    "      label = \"Дверь\";"
    "      : edit_box { key = \"dw\"; label = \"Ширина, мм\"; edit_width = 7; }"
    "      : edit_box { key = \"tl\"; label = \"Полотно, мм\"; edit_width = 7; }"
    "      : radio_column {"
    "        key = \"nl\";"
    "        : radio_button { key = \"n1\"; label = \"1 створка\"; }"
    "        : radio_button { key = \"n2\"; label = \"2 створки\"; }"
    "      }"
    "      : boxed_radio_row {"
    "        key = \"da\"; label = \"Открывание, °\";"
    "        : radio_button { key = \"a30\"; label = \"30\"; }"
    "        : radio_button { key = \"a45\"; label = \"45\"; }"
    "        : radio_button { key = \"a90\"; label = \"90\"; }"
    "      }"
    "      : spacer { height = 0.5; }"
    "      : button { key = \"bdoor\"; label = \"Дверь\"; }"
    "    }"
    "    : boxed_column {"
    "      label = \"Окно\";"
    "      : edit_box { key = \"ww\"; label = \"Ширина, мм\"; edit_width = 7; }"
    "      : edit_box { key = \"fd\"; label = \"Рама, мм\"; edit_width = 7; }"
    "      : toggle { key = \"sl\"; label = \"Подоконник\"; }"
    "      : edit_box { key = \"so\"; label = \"Вынос, мм\"; edit_width = 7; }"
    "      : spacer { height = 0.5; }"
    "      : button { key = \"bwin\"; label = \"Окно\"; }"
    "    }"
    "    : boxed_column {"
    "      label = \"Проём\";"
    "      : edit_box { key = \"pw\"; label = \"Ширина, мм\"; edit_width = 7; }"
    "      : spacer { height = 0.5; }"
    "      : button { key = \"bpr\"; label = \"Проём\"; }"
    "    }"
    "  }"
    "  : toggle { key = \"rep\"; label = \"Возвращаться в окно после вставки\"; }"
    "  : row {"
    "    : spacer { width = 1; }"
    "    : button { key = \"cancel\"; label = \"Закрыть\"; is_cancel = true; fixed_width = true; width = 14; }"
    "  }"
    "  errtile;"
    "}"
  )
)

(defun ak:dcl-file (/ fn f)
  (setq fn (strcat (getvar "TEMPPREFIX") "akplan_v16.dcl")
        f  (open fn "w"))
  (foreach s (ak:dcl-lines) (write-line s f))
  (close f)
  fn
)

(defun ak:num (v) (rtos v 2 (if (equal v (fix v) 1e-6) 0 1)))

(defun ak:dlg-init ()
  (set_tile "tw" (ak:num *ak:tw*))
  (set_tile "al" *ak:al*)
  (set_tile "dw" (ak:num *ak:dw*))
  (set_tile "tl" (ak:num *ak:tl*))
  (set_tile "nl" (if (= *ak:nl* "2") "n2" "n1"))
  (set_tile "da" (strcat "a" *ak:da*))
  (set_tile "ww" (ak:num *ak:ww*))
  (set_tile "fd" (ak:num *ak:fd*))
  (set_tile "sl" *ak:sl*)
  (set_tile "so" (ak:num *ak:so*))
  (mode_tile "so" (if (= *ak:sl* "1") 0 1))
  (set_tile "pw" (ak:num *ak:pw*))
  (set_tile "rep" *ak:rep*)
)

;; проверить поля и сохранить; T - всё верно
(defun ak:dlg-save (/ vals bad)
  (setq vals (mapcar '(lambda (k / v) (setq v (distof (get_tile k) 2))
                        (cons k (if (and v (> v 0)) v)))
                     '("tw" "dw" "tl" "ww" "fd" "so" "pw")))
  (if (setq bad (vl-some '(lambda (x) (if (null (cdr x)) (car x))) vals))
    (progn
      (set_tile "error" "Неверное число в поле (нужно > 0)")
      (mode_tile bad 2)
      nil
    )
    (progn
      (setq *ak:tw*  (ak:setcfg "TW" (cdr (assoc "tw" vals)))
            *ak:dw*  (ak:setcfg "DW" (cdr (assoc "dw" vals)))
            *ak:tl*  (ak:setcfg "TL" (cdr (assoc "tl" vals)))
            *ak:ww*  (ak:setcfg "WW" (cdr (assoc "ww" vals)))
            *ak:fd*  (ak:setcfg "FD" (cdr (assoc "fd" vals)))
            *ak:so*  (ak:setcfg "SO" (cdr (assoc "so" vals)))
            *ak:pw*  (ak:setcfg "PW" (cdr (assoc "pw" vals)))
            *ak:al*  (ak:setstr "AL" (get_tile "al"))
            *ak:nl*  (ak:setstr "NL" (if (= (get_tile "nl") "n2") "2" "1"))
            *ak:sl*  (ak:setstr "SL" (get_tile "sl"))
            *ak:rep* (ak:setstr "REP" (get_tile "rep"))
            *ak:da*  (ak:setstr "DA" (substr (get_tile "da") 2)))
      (set_tile "error" "")
      T
    )
  )
)

;; выполнить построение; Esc возвращает в окно, а не обрывает команду
(defun ak:safe (fn args / r m)
  (ak:begin)
  (setq r (vl-catch-all-apply fn args))
  (redraw)
  (ak:end)
  (if (vl-catch-all-error-p r)
    (progn
      (setq m (vl-catch-all-error-message r))
      (if (not (wcmatch m "*cancel*,*Cancel*,*CANCEL*,*quit*,*exit*,*отмен*,*Отмен*,*ОТМЕН*"))
        (princ (strcat "\nОшибка: " m))
      )
    )
  )
)

(defun c:AKPLAN (/ *error* dcl id res run)
  (setq *error* ak:err
        dcl     (ak:dcl-file)
        run     T)
  (while run
    (setq res 0
          id  (load_dialog dcl))
    (if (and (>= id 0) (new_dialog "akplan" id))
      (progn
        (ak:dlg-init)
        (action_tile "sl"    "(mode_tile \"so\" (if (= $value \"1\") 0 1))")
        (action_tile "bwall" "(if (ak:dlg-save) (done_dialog 2))")
        (action_tile "bdoor" "(if (ak:dlg-save) (done_dialog 3))")
        (action_tile "bwin"  "(if (ak:dlg-save) (done_dialog 4))")
        (action_tile "bpr"   "(if (ak:dlg-save) (done_dialog 5))")
        (action_tile "cancel" "(done_dialog 0)")
        (setq res (start_dialog))
        (unload_dialog id)
      )
      (progn
        (if (>= id 0) (unload_dialog id))
        (princ (strcat "\nНе удалось открыть диалог: " dcl))
      )
    )
    (cond
      ((= res 2) (ak:safe 'ak:wall-run (list *ak:tw* *ak:al*)))
      ((= res 3) (ak:safe 'ak:door-run (list *ak:dw* *ak:nl*)))
      ((= res 4) (ak:safe 'ak:win-run (list *ak:ww* *ak:sl*)))
      ((= res 5) (ak:safe 'ak:opening (list '*ak:pw* "PW" *ak:pw*)))
    )
    (if (or (< res 2) (/= *ak:rep* "1")) (setq run nil))
  )
  (princ)
)

;;; ---------- короткие имена ----------
(defun c:AKW () (c:AKWALL))
(defun c:AKD () (c:AKDOOR))
(defun c:AKO () (c:AKWIN))
(defun c:AKP () (c:AKPROEM))
(defun c:AK  () (c:AKPLAN))

(princ "\nAK_PLAN v1.11: AKPLAN(AK) - окно; AKWALL(AKW) AKDOOR(AKD) AKWIN(AKO) AKPROEM(AKP) AKSET AKCROSS")
(princ)
