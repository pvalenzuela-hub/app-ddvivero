-- =======================================================================================
-- Aplicación de Productos: mezclas con varios productos en un mismo registro.
-- Solicitado por Jaime Ortiz (Viveros DyD), 03 DIC 2026.
--
-- Cada aplicación (APLICACION) puede tener varios productos (APLICACION_PRODUCTO), cada uno
-- con su tipo, forma de dosis, unidad y dosis. El agua (litros preparados / utilizados) y la
-- superficie son de la mezcla completa. Los lotes se siguen guardando una vez (APLICACION_LOTE).
--
-- Compatibilidad: las columnas de producto de APLICACION (IdTipoInsumo, IdInsumo, FormaDosis,
-- IdUnidad, Dosis, ProductoTotal, ProductoUtilizado) se siguen llenando con el PRIMER producto
-- de la mezcla, para no romper la carga diaria a viverocrm ni lecturas antiguas. El detalle
-- completo está en APLICACION_PRODUCTO.
--
-- Script idempotente: puede ejecutarse más de una vez.
-- =======================================================================================

IF OBJECT_ID('dbo.APLICACION_PRODUCTO', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.APLICACION_PRODUCTO (
        IdAplicacion       int            NOT NULL CONSTRAINT FK_APLICACION_PRODUCTO_APLICACION REFERENCES dbo.APLICACION (IdAplicacion),
        Linea              int            NOT NULL,
        IdTipoInsumo       int            NOT NULL CONSTRAINT FK_APLICACION_PRODUCTO_TIPO REFERENCES dbo.Tipo_Insumo (idTipoInsumo),
        IdInsumo           int            NOT NULL CONSTRAINT FK_APLICACION_PRODUCTO_INSUMO REFERENCES dbo.INSUMO (IdInsumo),
        -- L: dosis por litro, C: dosis por 100 L, T: cantidad total, H: dosis por hectárea
        FormaDosis         char(1)        NOT NULL CONSTRAINT CK_APLICACION_PRODUCTO_FORMA CHECK (FormaDosis IN ('L','C','T','H')),
        IdUnidad           int            NOT NULL CONSTRAINT FK_APLICACION_PRODUCTO_UNIDAD REFERENCES dbo.TBL_UNIDADES (IdUnidad),
        Dosis              decimal(18,6)  NOT NULL CONSTRAINT CK_APLICACION_PRODUCTO_DOSIS CHECK (Dosis > 0),
        ProductoTotal      decimal(18,6)  NOT NULL,
        ProductoUtilizado  decimal(18,6)  NOT NULL,
        CONSTRAINT PK_APLICACION_PRODUCTO PRIMARY KEY (IdAplicacion, Linea),
        CONSTRAINT UQ_APLICACION_PRODUCTO_INSUMO UNIQUE (IdAplicacion, IdInsumo)
    );

    CREATE INDEX IX_APLICACION_PRODUCTO_INSUMO ON dbo.APLICACION_PRODUCTO (IdInsumo);
END
GO

-- Migra las aplicaciones existentes (un producto cada una) a la tabla nueva.
INSERT INTO dbo.APLICACION_PRODUCTO (IdAplicacion, Linea, IdTipoInsumo, IdInsumo, FormaDosis, IdUnidad, Dosis, ProductoTotal, ProductoUtilizado)
SELECT a.IdAplicacion, 1, a.IdTipoInsumo, a.IdInsumo, a.FormaDosis, a.IdUnidad, a.Dosis, a.ProductoTotal, a.ProductoUtilizado
FROM dbo.APLICACION a
WHERE NOT EXISTS (SELECT 1 FROM dbo.APLICACION_PRODUCTO p WHERE p.IdAplicacion = a.IdAplicacion);
GO

IF TYPE_ID('dbo.TT_AplicacionProductos') IS NULL
    CREATE TYPE dbo.TT_AplicacionProductos AS TABLE (
        Linea         int            NOT NULL PRIMARY KEY,
        IdTipoInsumo  int            NOT NULL,
        IdInsumo      int            NOT NULL,
        FormaDosis    char(1)        NOT NULL,
        IdUnidad      int            NOT NULL,
        Dosis         decimal(18,6)  NOT NULL
    );
GO

-- Graba una aplicación con su mezcla de productos y sus lotes en una sola transacción.
-- Los totales de cada producto se calculan aquí para que siempre coincidan con la fórmula.
CREATE OR ALTER PROCEDURE dbo.SP_APLICACION_GRABAR_MEZCLA
    @FechaAplicacion   datetime,
    @IdAplicador       int,
    @Motivo            varchar(200),
    @LitrosPreparados  decimal(18,3),
    @SuperficieM2      decimal(18,3),
    @LitrosUtilizados  decimal(18,3),
    @UsoTotalMezcla    bit,
    @Observaciones     varchar(1000),
    @IdUsuarioRegistro int,
    @Productos         dbo.TT_AplicacionProductos READONLY,
    @Lotes             dbo.TT_ListaLotes READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM @Productos)
        THROW 50010, 'Debe agregar al menos un producto a la mezcla.', 1;

    IF EXISTS (SELECT IdInsumo FROM @Productos GROUP BY IdInsumo HAVING COUNT(*) > 1)
        THROW 50011, 'Un mismo producto está repetido en la mezcla.', 1;

    IF EXISTS (SELECT 1 FROM @Productos WHERE Dosis <= 0 OR FormaDosis NOT IN ('L','C','T','H'))
        THROW 50012, 'Cada producto debe tener una dosis mayor que cero y una forma de ingreso válida.', 1;

    IF EXISTS (SELECT 1 FROM @Productos WHERE FormaDosis = 'H') AND ISNULL(@SuperficieM2, 0) <= 0
        THROW 50013, 'Indique la superficie tratada para los productos con dosis por hectárea.', 1;

    IF EXISTS (SELECT 1 FROM @Productos p LEFT JOIN dbo.INSUMO i ON i.IdInsumo = p.IdInsumo WHERE i.IdInsumo IS NULL)
        THROW 50014, 'Uno o más productos no existen.', 1;

    IF NOT EXISTS (SELECT 1 FROM @Lotes)
        THROW 50001, 'Debe seleccionar al menos un lote.', 1;

    IF EXISTS (SELECT 1 FROM @Lotes l LEFT JOIN dbo.PEDIDO_DETALLE d ON d.IdPedidodet = l.IdPedidodet WHERE d.IdPedidodet IS NULL)
        THROW 50002, 'Uno o más lotes seleccionados no existen.', 1;

    IF @UsoTotalMezcla = 1
        SET @LitrosUtilizados = @LitrosPreparados;

    IF NOT EXISTS (SELECT 1 FROM @Productos WHERE FormaDosis = 'H')
        SET @SuperficieM2 = NULL;

    -- Productos con sus totales, renumerados 1..n en el orden recibido.
    DECLARE @Mezcla TABLE (
        Linea int NOT NULL PRIMARY KEY, IdTipoInsumo int, IdInsumo int, FormaDosis char(1), IdUnidad int,
        Dosis decimal(18,6), ProductoTotal decimal(18,6), ProductoUtilizado decimal(18,6));

    INSERT INTO @Mezcla (Linea, IdTipoInsumo, IdInsumo, FormaDosis, IdUnidad, Dosis, ProductoTotal, ProductoUtilizado)
    SELECT  ROW_NUMBER() OVER (ORDER BY p.Linea),
            p.IdTipoInsumo, p.IdInsumo, p.FormaDosis, p.IdUnidad, p.Dosis, t.Total,
            t.Total * @LitrosUtilizados / @LitrosPreparados
    FROM @Productos p
    CROSS APPLY (SELECT CAST(CASE p.FormaDosis
                                WHEN 'L' THEN @LitrosPreparados * p.Dosis
                                WHEN 'C' THEN @LitrosPreparados * p.Dosis / 100
                                WHEN 'T' THEN p.Dosis
                                WHEN 'H' THEN @SuperficieM2 * p.Dosis / 10000
                             END AS decimal(18,6)) AS Total) t;

    DECLARE @IdAplicacion int;

    BEGIN TRANSACTION;

    -- La cabecera guarda el primer producto por compatibilidad (ver encabezado del script).
    INSERT INTO dbo.APLICACION (
        FechaAplicacion, IdAplicador, IdTipoInsumo, IdInsumo, Motivo, FormaDosis, IdUnidad, Dosis,
        LitrosPreparados, SuperficieM2, LitrosUtilizados, UsoTotalMezcla, ProductoTotal, ProductoUtilizado,
        Observaciones, IdUsuarioRegistro)
    SELECT  @FechaAplicacion, @IdAplicador, m.IdTipoInsumo, m.IdInsumo, NULLIF(LTRIM(RTRIM(@Motivo)), ''), m.FormaDosis, m.IdUnidad, m.Dosis,
            @LitrosPreparados, @SuperficieM2, @LitrosUtilizados, @UsoTotalMezcla, m.ProductoTotal, m.ProductoUtilizado,
            NULLIF(LTRIM(RTRIM(@Observaciones)), ''), @IdUsuarioRegistro
    FROM @Mezcla m
    WHERE m.Linea = 1;

    SET @IdAplicacion = SCOPE_IDENTITY();

    INSERT INTO dbo.APLICACION_PRODUCTO (IdAplicacion, Linea, IdTipoInsumo, IdInsumo, FormaDosis, IdUnidad, Dosis, ProductoTotal, ProductoUtilizado)
    SELECT @IdAplicacion, Linea, IdTipoInsumo, IdInsumo, FormaDosis, IdUnidad, Dosis, ProductoTotal, ProductoUtilizado
    FROM @Mezcla;

    INSERT INTO dbo.APLICACION_LOTE (IdAplicacion, IdPedidodet, Bandejas, Plantas)
    SELECT @IdAplicacion, d.IdPedidodet, ISNULL(d.Saldo_Bandeja, 0), ISNULL(d.Saldo_Plantas, 0)
    FROM @Lotes l
    INNER JOIN dbo.PEDIDO_DETALLE d ON d.IdPedidodet = l.IdPedidodet;

    COMMIT TRANSACTION;

    SELECT @IdAplicacion AS IdAplicacion;
END
GO

-- Procedimiento de un solo producto (versión 1.0.0.243 y anteriores): ahora también
-- registra su producto en APLICACION_PRODUCTO.
CREATE OR ALTER PROCEDURE dbo.SP_APLICACION_GRABAR
    @FechaAplicacion   datetime,
    @IdAplicador       int,
    @IdTipoInsumo      int,
    @IdInsumo          int,
    @Motivo            varchar(200),
    @FormaDosis        char(1),
    @IdUnidad          int,
    @Dosis             decimal(18,6),
    @LitrosPreparados  decimal(18,3),
    @SuperficieM2      decimal(18,3),
    @LitrosUtilizados  decimal(18,3),
    @UsoTotalMezcla    bit,
    @Observaciones     varchar(1000),
    @IdUsuarioRegistro int,
    @Lotes             dbo.TT_ListaLotes READONLY
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Productos dbo.TT_AplicacionProductos;
    INSERT INTO @Productos (Linea, IdTipoInsumo, IdInsumo, FormaDosis, IdUnidad, Dosis)
    VALUES (1, @IdTipoInsumo, @IdInsumo, @FormaDosis, @IdUnidad, @Dosis);

    EXEC dbo.SP_APLICACION_GRABAR_MEZCLA
        @FechaAplicacion = @FechaAplicacion, @IdAplicador = @IdAplicador, @Motivo = @Motivo,
        @LitrosPreparados = @LitrosPreparados, @SuperficieM2 = @SuperficieM2, @LitrosUtilizados = @LitrosUtilizados,
        @UsoTotalMezcla = @UsoTotalMezcla, @Observaciones = @Observaciones, @IdUsuarioRegistro = @IdUsuarioRegistro,
        @Productos = @Productos, @Lotes = @Lotes;
END
GO

-- Historial: devuelve dos resultados.
--   1) Una fila por aplicación (Producto y Tipo con todos los productos de la mezcla).
--      FormaDosis, Dosis, Unidad, ProductoTotal y ProductoUtilizado son del primer producto,
--      solo por compatibilidad con la versión 1.0.0.243.
--   2) Los productos de esas aplicaciones, uno por fila.
-- @Texto busca en producto, aplicador o N° de lote.
CREATE OR ALTER PROCEDURE dbo.SP_APLICACION_HISTORIAL
    @Desde            date,
    @Hasta            date,
    @Texto            varchar(100) = NULL,
    @IncluirAnuladas  bit = 0
AS
BEGIN
    SET NOCOUNT ON;

    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');

    SELECT a.IdAplicacion
    INTO #Apps
    FROM dbo.APLICACION a
    LEFT JOIN dbo.VENDEDOR ve ON ve.IdVendedor = a.IdAplicador
    WHERE a.FechaAplicacion >= @Desde
      AND a.FechaAplicacion < DATEADD(day, 1, @Hasta)
      AND (@IncluirAnuladas = 1 OR a.Anulada = 0)
      AND (@Texto IS NULL
           OR ve.NOMBRE LIKE '%' + @Texto + '%'
           OR EXISTS (SELECT 1 FROM dbo.APLICACION_PRODUCTO ap
                      INNER JOIN dbo.INSUMO i ON i.IdInsumo = ap.IdInsumo
                      WHERE ap.IdAplicacion = a.IdAplicacion
                        AND i.Descripcion LIKE '%' + @Texto + '%')
           OR EXISTS (SELECT 1 FROM dbo.APLICACION_LOTE al2
                      WHERE al2.IdAplicacion = a.IdAplicacion
                        AND CAST(al2.IdPedidodet AS varchar(20)) = @Texto));

    SELECT  a.IdAplicacion,
            a.FechaAplicacion,
            ISNULL(ve.NOMBRE, '')        AS Aplicador,
            ISNULL(pr.Tipos, '')         AS Tipo,
            ISNULL(pr.Productos, '')     AS Producto,
            pr.CantProductos,
            a.FormaDosis,
            a.Dosis,
            u.Descripcion                AS Unidad,
            a.SuperficieM2,
            a.LitrosPreparados,
            a.LitrosUtilizados,
            a.LitrosPreparados - a.LitrosUtilizados AS LitrosSobrantes,
            a.ProductoTotal,
            a.ProductoUtilizado,
            x.CantLotes,
            x.Bandejas,
            x.Plantas,
            x.Lotes,
            ISNULL(a.Motivo, '')         AS Motivo,
            ISNULL(a.Observaciones, '')  AS Observaciones,
            a.Anulada
    FROM #Apps f
    INNER JOIN dbo.APLICACION a   ON a.IdAplicacion = f.IdAplicacion
    LEFT JOIN dbo.VENDEDOR ve     ON ve.IdVendedor = a.IdAplicador
    LEFT JOIN dbo.TBL_UNIDADES u  ON u.IdUnidad = a.IdUnidad
    CROSS APPLY (
        SELECT  COUNT(*) AS CantProductos,
                STRING_AGG(CAST(ISNULL(i.Descripcion, '') AS varchar(max)), ' + ') WITHIN GROUP (ORDER BY ap.Linea) AS Productos,
                (SELECT STRING_AGG(t.Descripcion, ', ')
                 FROM (SELECT DISTINCT ti.Descripcion
                       FROM dbo.APLICACION_PRODUCTO ap2
                       INNER JOIN dbo.Tipo_Insumo ti ON ti.idTipoInsumo = ap2.IdTipoInsumo
                       WHERE ap2.IdAplicacion = a.IdAplicacion) t) AS Tipos
        FROM dbo.APLICACION_PRODUCTO ap
        LEFT JOIN dbo.INSUMO i ON i.IdInsumo = ap.IdInsumo
        WHERE ap.IdAplicacion = a.IdAplicacion
    ) pr
    CROSS APPLY (
        SELECT  COUNT(*)        AS CantLotes,
                SUM(al.Bandejas) AS Bandejas,
                SUM(al.Plantas)  AS Plantas,
                STRING_AGG(CAST(al.IdPedidodet AS varchar(max)), ', ') WITHIN GROUP (ORDER BY al.IdPedidodet) AS Lotes
        FROM dbo.APLICACION_LOTE al
        WHERE al.IdAplicacion = a.IdAplicacion
    ) x
    ORDER BY a.FechaAplicacion DESC, a.IdAplicacion DESC;

    SELECT  ap.IdAplicacion,
            ap.Linea,
            ISNULL(i.Descripcion, '')    AS Producto,
            ISNULL(ti.Descripcion, '')   AS Tipo,
            ap.FormaDosis,
            ap.Dosis,
            u.Descripcion                AS Unidad,
            ap.ProductoTotal,
            ap.ProductoUtilizado
    FROM #Apps f
    INNER JOIN dbo.APLICACION_PRODUCTO ap ON ap.IdAplicacion = f.IdAplicacion
    LEFT JOIN dbo.INSUMO i        ON i.IdInsumo = ap.IdInsumo
    LEFT JOIN dbo.Tipo_Insumo ti  ON ti.idTipoInsumo = ap.IdTipoInsumo
    LEFT JOIN dbo.TBL_UNIDADES u  ON u.IdUnidad = ap.IdUnidad
    ORDER BY ap.IdAplicacion, ap.Linea;
END
GO

-- Bitácora de aplicaciones de un lote (Consulta Lote): una fila por producto aplicado.
CREATE OR ALTER PROCEDURE dbo.SP_APLICACION_POR_LOTE
    @IdPedidodet int
AS
BEGIN
    SET NOCOUNT ON;

    SELECT  a.FechaAplicacion,
            ISNULL(i.Descripcion, '')    AS Producto,
            ISNULL(ti.Descripcion, '')   AS Tipo,
            ap.FormaDosis,
            ap.Dosis,
            u.Descripcion                AS Unidad,
            ISNULL(ve.NOMBRE, '')        AS Aplicador,
            ISNULL(a.Motivo, '')         AS Motivo,
            ISNULL(a.Observaciones, '')  AS Observaciones,
            (SELECT COUNT(*) FROM dbo.APLICACION_LOTE x WHERE x.IdAplicacion = a.IdAplicacion) AS CantLotes,
            a.IdAplicacion
    FROM dbo.APLICACION_LOTE al
    INNER JOIN dbo.APLICACION a          ON a.IdAplicacion = al.IdAplicacion
    INNER JOIN dbo.APLICACION_PRODUCTO ap ON ap.IdAplicacion = a.IdAplicacion
    LEFT JOIN dbo.INSUMO i        ON i.IdInsumo = ap.IdInsumo
    LEFT JOIN dbo.Tipo_Insumo ti  ON ti.idTipoInsumo = ap.IdTipoInsumo
    LEFT JOIN dbo.TBL_UNIDADES u  ON u.IdUnidad = ap.IdUnidad
    LEFT JOIN dbo.VENDEDOR ve     ON ve.IdVendedor = a.IdAplicador
    WHERE al.IdPedidodet = @IdPedidodet
      AND a.Anulada = 0
    ORDER BY a.FechaAplicacion DESC, a.IdAplicacion DESC, ap.Linea;
END
GO
