-- Consulta Lote: nueva opcion para modificar la cantidad solicitada de plantas de un lote sin sembrar,
-- y correccion de Modifica Precio Lote para que tambien actualice el total del pedido.

-- ================================================================================================
-- Description:	Modifica la cantidad solicitada de un lote en estado PEDIDO (0).
--				Recalcula bandejas, total del lote, total del pedido y semilla reservada.
-- ================================================================================================
CREATE OR ALTER PROCEDURE [vivero].[SP_ActualizaCantidadLote]
	@NumLote int,
	@Cantidad int,
	@Usuario varchar(10)
AS
BEGIN
	SET NOCOUNT ON
	SET XACT_ABORT ON

	DECLARE @CantidadActual int, @Estado int, @LoteOriginal int, @IdPedido int, @IdFamilia int,
			@IdVariedad int, @Celdas int, @Precio float, @TotalLote float, @Unitario float,
			@Bandejas decimal(10,2), @TotalNeto float, @Reservado float

	IF ISNULL(@Cantidad,0) <= 0
	BEGIN
		RAISERROR('La cantidad debe ser mayor que cero.', 16, 1)
		RETURN
	END

	BEGIN TRANSACTION

	SELECT	@CantidadActual = A.CANTIDAD, @Estado = A.ESTADO, @LoteOriginal = ISNULL(A.Nro_Lote_Original,0),
			@IdPedido = A.IdPedido, @IdFamilia = A.IdFamilia, @IdVariedad = A.IdVariedad,
			@Celdas = B.Cantidad, @Precio = A.Precio_Neto, @TotalLote = ISNULL(A.TOTAL_LOTE,0)
	FROM PEDIDO_DETALLE A WITH (UPDLOCK, HOLDLOCK)
	JOIN TBL_TIPO_BANDEJA B ON B.IdTipoBandeja = A.IdTipoBandeja
	WHERE A.IdPedidodet = @NumLote

	IF @IdPedido IS NULL OR @Estado <> 0
	BEGIN
		ROLLBACK TRANSACTION
		RAISERROR('Solo se puede modificar la cantidad de lotes en estado PEDIDO.', 16, 1)
		RETURN
	END

	IF @LoteOriginal > 0 OR EXISTS (SELECT 1 FROM PEDIDO_DETALLE WHERE Nro_Lote_Original = @NumLote AND ESTADO <> 9)
	BEGIN
		ROLLBACK TRANSACTION
		RAISERROR('No se puede modificar la cantidad de lotes hijos ni de lotes que tienen lotes hijos.', 16, 1)
		RETURN
	END

	-- Precio_Neto se guarda redondeado: se usa el valor unitario real del lote cuando equivale a ese precio
	SET @Unitario = @Precio
	IF @CantidadActual > 0 AND ABS(@TotalLote / @CantidadActual - @Precio) <= 0.01
		SET @Unitario = @TotalLote / @CantidadActual

	-- Mismo calculo que al crear el pedido
	SET @Bandejas = ROUND(CONVERT(float, @Cantidad) / @Celdas, 1)
	IF @Bandejas < 1 SET @Bandejas = 1

	UPDATE PEDIDO_DETALLE
		SET CANTIDAD = @Cantidad,
			Cant_Bandeja = @Bandejas,
			TOTAL_LOTE = ROUND(@Cantidad * @Unitario, 0),
			Comentario = ISNULL(Comentario,'') + ' ( ' + @Usuario + ':' + FORMAT(GETDATE(),'dd/MM/yyyy')
						+ ' Modifica Cantidad Plantas. Cantidad anterior=' + CONVERT(varchar, @CantidadActual) + ')'
	WHERE IdPedidodet = @NumLote

	SET @TotalNeto = (SELECT SUM(TOTAL_LOTE) FROM PEDIDO_DETALLE WHERE IdPedido = @IdPedido AND ESTADO <> 9)

	UPDATE PEDIDO_HEADER
		SET TOTAL_NETO = @TotalNeto,
			TOTAL_PEDIDO = @TotalNeto * 1.19
	WHERE IdPedido = @IdPedido

	SET @Reservado = (SELECT ISNULL(SUM(CANTIDAD),0) FROM PEDIDO_DETALLE
						WHERE IdFamilia = @IdFamilia AND IdVariedad = @IdVariedad
						AND Aporta_Semilla = 'N' AND ESTADO = 0)

	UPDATE COSTO_SEMILLA
		SET Stock_Reservado = @Reservado
	WHERE IDFamilia = @IdFamilia AND IDVariedad = @IdVariedad

	UPDATE Saldo_Variedad
		SET Reservado = @Reservado
	WHERE IdVariedad = @IdVariedad AND EsSaldoActual = 'S'

	COMMIT TRANSACTION
END
GO

-- =============================================
-- Description:	Actualiza Precio Unitario
-- =============================================
ALTER PROCEDURE [vivero].[SP_ActualizaPrecioLote]
	@NumLote int,
	@Precio_Neto float,
	@Usuario varchar(10)
	
	
AS
DECLARE
@Precio_Neto_Actual float,
@Comentario varchar(200),
@IdPedido int,
@Total_Neto float
BEGIN
	
	If Exists (Select 1 From PEDIDO_DETALLE Where Idpedidodet = @NumLote And Estado < 4)
	Begin
		Set @Precio_Neto_Actual = (Select Precio_Neto From Pedido_Detalle Where Idpedidodet = @NumLote)
		Set @Comentario =  ' ( '+@usuario+':'+FORMAT(Getdate(),'dd/MM/yyyy')+' Modifica Precio Neto. Precio anterior='+FORMAT(@Precio_Neto_Actual,'####0.00')+')'
		Update Pedido_Detalle
			Set Precio_Neto = @Precio_Neto, TOTAL_LOTE = CANTIDAD * @Precio_Neto, Comentario = ISNULL(Comentario,'')+ @Comentario
		Where IdPedidodet = @NumLote
		And Estado < 4

		-- Actualiza el total del pedido
		Set @IdPedido = (Select IdPedido From Pedido_Detalle Where Idpedidodet = @NumLote)
		Set @Total_Neto = (Select SUM(Total_Lote) From Pedido_Detalle Where IdPedido = @IdPedido And Estado <> 9)
		Update Pedido_Header
			Set TOTAL_NETO = @Total_Neto, TOTAL_PEDIDO = @Total_Neto * 1.19
		Where IdPedido = @IdPedido
	End
END
GO
