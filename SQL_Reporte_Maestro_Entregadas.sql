-- Reporte Maestro de Lotes: columna Plantas_Entregadas (version 1.0.0.245)
-- Suma de plantas de las guias de despacho del lote. No descuenta devoluciones por nota de credito.
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =======================================================================================
-- Author:		Paulo Valenzuela
-- Create date: 29 JUN 2013
-- Last change: 15 DEC 2026  agrega Plantas_Entregadas (plantas de las guias de despacho del lote)
-- Description:	Reporte de Lotes por Sembrar
-- =======================================================================================
ALTER PROCEDURE [dbo].[SP_CONSULTA_LOTE_x_SEMBRAR]
		@Fecha_Desde datetime

AS
BEGIN

		Select	a.IdPedidodet,
				a.IdPedido,
				Rtrim(c.APELLIDO) + ' ' + c.NOMBRE Cliente,
				e.Descrip,
				f.Descripcion,
				FORMAT(b.Fecha,'dd/MM/yyyy') Fecha_Pedido,
				a.CANTIDAD,
				d.Cantidad Tipo,
				Case
					When a.Cant_Band_CInicial is not null Then Rtrim(Convert(char,a.Cant_Band_CInicial))+'-'+Convert(char,a.Cant_Celdas_Vacias_Cinicial)
					Else ''
				End Bandejas,
				isnull(a.Conteo_Inicial,0) Conteo_Siembra,
				isnull(FORMAT(a.Fecha_CInicial,'dd/MM/yyyy'),'') Fecha_Conteo_Siembra,
				SUBSTRING(isnull(a.Comentario,''),1,200) Comentario,
				FORMAT(a.Fecha_Inicio,'dd/MM/yyyy') FechaSiembra,
				FORMAT(a.Fecha_Entrega,'dd/MM/yyyy') FechaEntrega,
				a.Aporta_Semilla,
				est.nombre Estado_Lote,
				DATEDIFF(day, GETDATE(), a.Fecha_Entrega) DiasFaltantesEntrega,
				case 
					when a.Fecha_CInicial is not null then DATEDIFF(day, a.Fecha_Inicio,a.Fecha_CInicial)
					else DATEDIFF(day, GETDATE(), a.Fecha_Inicio)
				end DiasPendientesSiembra,
				case when a.RequiereGestion=1 then 'SI' else 'NO' end RequiereGestion,
				a.Saldo_Plantas,
				a.Saldo_Bandeja,
				isnull(a.Ubicacion,'') Ubicacion,
				a.Num_Nave,
				case when a.[FechaAutorizacionCliente] is null then '' else FORMAT([FechaAutorizacionCliente], 'dd/MM/yyyy') end FechaAutorizacionCliente,
				case when a.[EsAprobPedido]=1 then 'OK' else '' end EsAprobPedido,
				case when a.[EsAprobSiembra]=1 then 'OK' else '' end EsAprobSiembra,
				case when a.[EsAprobConteo]=1 then 'OK' else '' end EsAprobConteo,
				case when a.[EsAprobAjuste]=1 then 'OK' else '' end EsAprobAjuste,
				case when a.[FechaRetiroCliente] is null then '' else FORMAT([FechaRetiroCliente], 'dd/MM/yyyy') end FechaRetiroCliente,
				isnull(a.TipoDespacho,'') Retiro,
				SUBSTRING(isnull(a.ObsDespacho,''),1,200) ComentarioRetiro,
				case when a.EsPreventa=1 then 'SI' else 'NO' end Preventa,
				ROUND(Convert(Decimal(18,4),a.Precio_Neto * 1.19, 2),2) [PrecioVentaIVA],
				a.Nro_Lote_Original [LotePadre],
				case when a.Fecha_Retiro is null then '' else FORMAT(a.Fecha_Retiro,'dd/MM/yyyy') end FechaRetiroReal,
				isnull((select sum(g.Cant_Plantas) from GUIA_LOTE g where g.IDPedidodet = a.IdPedidodet),0) Plantas_Entregadas
		From Pedido_detalle a
		inner join PEDIDO_HEADER b on b.IdPedido = a.IdPedido
		inner join CLIENTE c on c.IDCLIENTE = b.IDCLIENTE
		inner join TBL_TIPO_BANDEJA d on d.IdTipoBandeja = a.IdTipoBandeja
		inner join Familia e on e.idfamilia = a.idfamilia
		inner join Tbl_Variedad f on f.idvariedad = a.idvariedad
		join [vivero].[tEstado] est on est.codigo = a.ESTADO
		Where	FORMAT(a.fecha_inicio,'yyyyMMdd') >= FORMAT(@Fecha_Desde,'yyyyMMdd')
		and		a.ESTADO <> 9
		Order by FORMAT(a.fecha_inicio,'yyyyMMdd')


END
GO
