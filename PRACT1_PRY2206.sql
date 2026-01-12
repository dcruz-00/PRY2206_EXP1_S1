-- ========================================
-- CASO 1
-- ========================================
-- ================================
-- ELIMINACIÓN PREVIA DEL CLIENTE 
-- Elimina el registro del cliente desde la tabla cliente_todosuma
-- Borra la fila que tiene el NRO_CLIENTE que coincide 
DELETE FROM cliente_todosuma
-- Hay que cambiar el NRO_CLIENTE para eliminar el cliente 
WHERE nro_cliente = 67;

COMMIT;

-- ==============================
-- BLOQUE PL/SQL 
-- Calcula los Pesos TODOSUMA asociados a los créditos solicitados por un cliente 

-- Obtiene los datos del cliente 
-- Suma los montos de créditos otorgados el año anterior 
-- Calcula los pesos base, y si corresponde, los pesos extras
-- Inserta el resultado en la tabla CLIENTE_TODOSUMA

-- !! El proceso se ejecuta individualmente por el cliente y el cálculo se realiza en PL/SQL
DECLARE
    /* Todos los datos deben cambiarse para agregar un cliente nuevo. */
    
    /* Parámetros de entrada del cliente */   
    v_numrun_cliente   CLIENTE.numrun%TYPE := 21242003;
    v_dvrun_cliente    CLIENTE.dvrun%TYPE  := '4';
    
    /* Parámetros del programa TODOSUMA */
    v_peso_base        NUMBER := 1200;
    v_extra_tramo1     NUMBER := 100;
    v_extra_tramo2     NUMBER := 300;
    v_extra_tramo3     NUMBER := 550;
    v_tramo1_max       NUMBER := 1000000;
    v_tramo2_max       NUMBER := 3000000;

    /* Variables de proceso */
    v_nro_cliente        CLIENTE.nro_cliente%TYPE;
    v_nombre_cliente     VARCHAR2(100);
    v_tipo_cliente       TIPO_CLIENTE.nombre_tipo_cliente%TYPE;
    v_total_creditos     NUMBER := 0;
    v_pesos_base_total   NUMBER := 0;
    v_pesos_extra_total  NUMBER := 0;
    v_total_pesos        NUMBER := 0;
    v_anio_anterior      NUMBER := EXTRACT(YEAR FROM SYSDATE) - 1;

BEGIN
    /* Obtención de los datos del cliente */
    SELECT  c.nro_cliente,
            c.pnombre || ' ' || NVL(c.snombre,'') || ' ' ||
            c.appaterno || ' ' || NVL(c.apmaterno,''),
            tc.nombre_tipo_cliente
    INTO    v_nro_cliente,
            v_nombre_cliente,
            v_tipo_cliente
    FROM cliente c
    JOIN tipo_cliente tc
      ON c.cod_tipo_cliente = tc.cod_tipo_cliente
    WHERE c.numrun = v_numrun_cliente
      AND c.dvrun  = v_dvrun_cliente;

    /* Suma de los montos de créditos del año anterior */
    SELECT NVL(SUM(monto_solicitado),0)
    INTO v_total_creditos
    FROM credito_cliente
    WHERE nro_cliente = v_nro_cliente
      AND EXTRACT(YEAR FROM fecha_otorga_cred) = v_anio_anterior;

    /* Cálculo de pesos base */
    v_pesos_base_total := (v_total_creditos / 100000) * v_peso_base;

    /* Cálculo de pesos extras SOLO para trabajadores INDEPENDIENTES */
    IF v_tipo_cliente = 'Trabajadores independientes' THEN
        IF v_total_creditos < v_tramo1_max THEN
            v_pesos_extra_total := (v_total_creditos / 100000) * v_extra_tramo1;
        ELSIF v_total_creditos <= v_tramo2_max THEN
            v_pesos_extra_total := (v_total_creditos / 100000) * v_extra_tramo2;
        ELSE
            v_pesos_extra_total := (v_total_creditos / 100000) * v_extra_tramo3;
        END IF;
    END IF;

    /* Calcula el total */
    v_total_pesos := v_pesos_base_total + v_pesos_extra_total;

    /* Inserta el resultado en la tabla CLIENTE_TODOSUMA*/
    INSERT INTO cliente_todosuma
    VALUES (
        v_nro_cliente,
        v_numrun_cliente || '-' || v_dvrun_cliente,
        v_nombre_cliente,
        v_tipo_cliente,
        v_total_creditos,
        v_total_pesos
    );

    COMMIT;
END;
/

-- ==============================
-- CONSULTA DE VERIFICACIÓN 
-- Permite visualizar los registros generados 
SELECT * FROM cliente_todosuma;



-- ========================================
-- CASO 2
-- ========================================

-- ================================
-- VARIABLES BIND
-- Se definen variables externas que se pueden asignar desde SQL*Plus o SQL Developer
-- Estas variables permiten pasar parámetros dinámicos al bloque PL/SQL
VARIABLE b_nro_cliente NUMBER
VARIABLE b_nro_credito NUMBER
VARIABLE b_cant_cuotas NUMBER

-- Asignación de valores de prueba a las variables bind
-- Se pueden cambiar según el cliente y crédito que se desee procesar
EXEC :b_nro_cliente := 3;
EXEC :b_nro_credito := 2004;
EXEC :b_cant_cuotas := 1;

-- ==============================
-- BLOQUE PL/SQL PRINCIPAL
-- Este bloque realiza la gestión de cuotas de un crédito de un cliente
-- Calcula nuevas cuotas según el tipo de crédito y condona la última cuota original
DECLARE
    /* =========================
       VARIABLES BIND
       ========================= */
    -- Variables locales que almacenan los parámetros ingresados
    v_nro_cliente      NUMBER := :b_nro_cliente;
    v_nro_credito      NUMBER := :b_nro_credito;
    v_cant_cuotas      NUMBER := :b_cant_cuotas;

    /* =========================
       VARIABLES DE TRABAJO
       ========================= */
    -- Variables para almacenar datos del crédito y últimas cuotas
    v_cod_credito      NUMBER;
    v_ultima_cuota     NUMBER;
    v_fecha_ult_venc   DATE;
    v_valor_ult_cuota  NUMBER;

    -- Variables para el cálculo de nuevas cuotas
    v_interes          NUMBER := 0;
    v_nueva_cuota      NUMBER;
    v_nueva_fecha      DATE;
    v_nuevo_valor      NUMBER;

    -- Variable para verificar créditos del año anterior
    v_cant_creditos_ant NUMBER;

BEGIN
    /* =====================================================
       OBTENER TIPO DE CRÉDITO
       ===================================================== */
    -- Recupera el tipo de crédito (Hipotecario, Consumo, Automotriz) del cliente
    SELECT cod_credito
    INTO v_cod_credito
    FROM credito_cliente
    WHERE nro_solic_credito = v_nro_credito
      AND nro_cliente = v_nro_cliente;

    /* =====================================================
       OBTENER ÚLTIMA CUOTA ORIGINAL
       ===================================================== */
    -- Obtiene la última cuota registrada, su fecha de vencimiento y valor
    SELECT MAX(nro_cuota),
           MAX(fecha_venc_cuota),
           MAX(valor_cuota)
    INTO v_ultima_cuota,
         v_fecha_ult_venc,
         v_valor_ult_cuota
    FROM cuota_credito_cliente
    WHERE nro_solic_credito = v_nro_credito;

    /* =====================================================
       DEFINIR INTERÉS SEGÚN TIPO DE CRÉDITO
       ===================================================== */
    -- Determina la tasa de interés a aplicar según el tipo de crédito y la cantidad de nuevas cuotas
    IF v_cod_credito = 1 THEN -- Hipotecario
        IF v_cant_cuotas = 1 THEN
            v_interes := 0;
        ELSIF v_cant_cuotas = 2 THEN
            v_interes := 0.005;
        END IF;
    ELSIF v_cod_credito = 2 THEN -- Consumo
        v_interes := 0.01;
    ELSIF v_cod_credito = 3 THEN -- Automotriz
        v_interes := 0.02;
    END IF;

    /* =====================================================
       CREACIÓN DE NUEVAS CUOTAS
       ===================================================== */
    -- Ciclo que genera las nuevas cuotas según la cantidad indicada
    FOR i IN 1 .. v_cant_cuotas LOOP
        v_nueva_cuota := v_ultima_cuota + i;
        v_nueva_fecha := ADD_MONTHS(v_fecha_ult_venc, i);
        v_nuevo_valor := v_valor_ult_cuota +
                         (v_valor_ult_cuota * v_interes);

        -- Inserta cada nueva cuota en la tabla CUOTA_CREDITO_CLIENTE
        INSERT INTO cuota_credito_cliente
        (
            nro_solic_credito,
            nro_cuota,
            fecha_venc_cuota,
            valor_cuota,
            fecha_pago_cuota,
            monto_pagado,
            saldo_por_pagar,
            cod_forma_pago
        )
        VALUES
        (
            v_nro_credito,
            v_nueva_cuota,
            v_nueva_fecha,
            v_nuevo_valor,
            NULL,
            NULL,
            NULL,
            NULL
        );
    END LOOP;

    /* =====================================================
       VERIFICAR CRÉDITOS AÑO ANTERIOR
       ===================================================== */
    -- Cuenta cuántos créditos tuvo el cliente el año anterior
    SELECT COUNT(*)
    INTO v_cant_creditos_ant
    FROM credito_cliente
    WHERE nro_cliente = v_nro_cliente
      AND EXTRACT(YEAR FROM fecha_solic_cred) =
          EXTRACT(YEAR FROM SYSDATE) - 1;

    /* =====================================================
       CONDONACIÓN DE ÚLTIMA CUOTA ORIGINAL
       ===================================================== */
    -- Si el cliente tenía más de un crédito el año anterior, se condona la última cuota original
    IF v_cant_creditos_ant > 1 THEN
        UPDATE cuota_credito_cliente
        SET monto_pagado      = valor_cuota,
            fecha_pago_cuota = fecha_venc_cuota,
            saldo_por_pagar  = 0
        WHERE nro_solic_credito = v_nro_credito
          AND nro_cuota = v_ultima_cuota;
    END IF;

    -- Confirma los cambios realizados en la base de datos
    COMMIT;

-- ==============================
-- MANEJO DE ERRORES
EXCEPTION
    -- Cuando no se encuentran datos en la consulta
    WHEN NO_DATA_FOUND THEN
        DBMS_OUTPUT.PUT_LINE('No se encontraron datos.');
    -- Captura cualquier otro error no controlado
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('Error: ' || SQLERRM);
END;
/
-- ==============================
-- CONSULTA DE VERIFICACIÓN
-- Muestra todas las cuotas registradas en la tabla CUOTA_CREDITO_CLIENTE
-- Permite revisar las nuevas cuotas insertadas y las posibles condonaciones
SELECT
    nro_solic_credito,
    nro_cuota,
    fecha_venc_cuota,
    valor_cuota,
    fecha_pago_cuota,
    monto_pagado,
    saldo_por_pagar,
    cod_forma_pago
FROM cuota_credito_cliente
ORDER BY nro_solic_credito, nro_cuota;





