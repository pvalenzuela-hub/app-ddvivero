-- Despachos: crear un despacho o marcarlo como Despachado ya no devuelve a AVISO CLIENTE
-- los lotes entregados sin saldo de plantas.

-- ================================================================================================
-- Author:		Paulo Valenzuela
-- Create date: 20/02/2015
-- Description:	Actualiza Tabla DespD
-- Mòdulo     : SP_ActualizaDespD
-- ================================================================================================
ALTER PROCEDURE [dbo].[SP_ActualizaDespD]
	@idDesp int,
	@NumLote int,
	@Orden int
	

AS
Declare @Band int,
@AcdoCom varchar(100)
BEGIN

	Set @Band = (Select Band From ControlDesp Where NumLote=@NumLote)
	Set @AcdoCom = (Select AcdoCom From ControlDesp Where NumLote=@NumLote)

	Insert Into DespD (idDesp, NumLote, Orden)
	Values (@idDesp, @NumLote, @Orden)
	
	
	Update DespD
		Set Band = @Band,
			AcdoCom = @AcdoCom
	Where NumLote = @NumLote
	
	Delete From ControlDesp Where NumLote = @NumLote
	
	Update PEDIDO_DETALLE
		set ESTADO=3,
		Fecha_Aviso = GETDATE()
	-- Un lote ya entregado (con guia y sin saldo) conserva su estado
	Where IdPedidodet = @NumLote
	AND NOT (ESTADO = 4 AND ISNULL(Saldo_Plantas,0) <= 0)
	
END
GO

-- ================================================================================================
-- Author:		Paulo Valenzuela
-- Create date: 20/02/2015
-- Description:	Actualiza Tabla DespH
-- Mòdulo     : SP_ActualizaDespH
-- ================================================================================================
ALTER PROCEDURE [dbo].[SP_ActualizaDespH]
	@idDesp int,
	@FechaDesp date,
	@NomChof varchar(50),
	@Patente varchar(10),
	@EstDesp int,
	@kminicial float = Null,
	@kmfinal float = Null,
	@horaini varchar(5) = Null,
	@horafin varchar(5) = Null

AS
Declare @NumDesp int,
@NumLote int

BEGIN

	If Exists(Select idDesp From DespH Where idDesp = @idDesp)
	Begin
		Update DespH
			Set NomChof = @NomChof,
				Patente = @Patente,
				EstDesp = @EstDesp,
				kminicial=@kminicial,
				kmfinal=@kmfinal,
				horaini=@horaini,
				horafin=@horafin,
				FechaActualizacion=GETDATE()
		Where	idDesp = @idDesp
		
		-- Actualiza Estado Lotes Despachados
		If @EstDesp = 1
		Begin

			DECLARE Cursor_EstadoLote CURSOR FOR

			Select	numlote 
			From DespD 
			Where idDesp = @idDesp

			OPEN Cursor_EstadoLote
			FETCH NEXT FROM Cursor_EstadoLote
			INTO @NumLote

			WHILE @@FETCH_STATUS = 0
			BEGIN		
				-- Estado = AVISO A CLIENTE Lote Listo para Emitir Guía
				Update PEDIDO_DETALLE
					Set ESTADO = 3,
						Fecha_Entrega = GETDATE()
					-- Un lote ya entregado (con guia y sin saldo) conserva su estado
					Where IdPedidodet = @NumLote
					AND NOT (ESTADO = 4 AND ISNULL(Saldo_Plantas,0) <= 0)

				FETCH NEXT FROM Cursor_EstadoLote
				INTO @NumLote
			END

			CLOSE Cursor_EstadoLote
			DEALLOCATE Cursor_EstadoLote

			Delete from ControlDesp
			where NumLote in (select NumLote from DespD where NumLote=ControlDesp.NumLote)
		End	
	End
	Else
	Begin

		Insert Into DespH (FechaDesp, NomChof, Patente, FechaCreacion, EstDesp)
				Values (@FechaDesp,@NomChof,@Patente,GETDATE(), @EstDesp)

		Set @NumDesp = @@IDENTITY
		Select @NumDesp
	End
END
GO
