Imports System.Data.SqlClient

Public Class ModificaCantidadPlantas
    Private Const TITULO As String = "Modifica Cantidad Plantas"
    Private cantidadActual As Integer
    Private celdasBandeja As Integer
    Private fechaInicio As Date

    Public Sub CargarDatos(ByVal lote As Integer, ByVal cantidad As Integer, ByVal celdas As Integer, ByVal inicio As Date)
        cantidadActual = cantidad
        celdasBandeja = celdas
        fechaInicio = inicio
        txtLote.Text = lote.ToString()
        txtCantidadActual.Text = Format(cantidad, "###,###,##0")
    End Sub

    Private Sub ModificaCantidadPlantas_Shown(sender As Object, e As EventArgs) Handles Me.Shown
        txtNuevaCantidad.Focus()
    End Sub

    Private Sub txtNuevaCantidad_KeyPress(sender As Object, e As KeyPressEventArgs) Handles txtNuevaCantidad.KeyPress
        If Not Char.IsControl(e.KeyChar) AndAlso Not Char.IsDigit(e.KeyChar) Then e.Handled = True
    End Sub

    Private Sub txtNuevaCantidad_TextChanged(sender As Object, e As EventArgs) Handles txtNuevaCantidad.TextChanged
        Dim nueva As Integer
        txtNuevasBandejas.Text = ""
        If celdasBandeja > 0 AndAlso Integer.TryParse(txtNuevaCantidad.Text, nueva) AndAlso nueva > 0 Then
            txtNuevasBandejas.Text = Format(Math.Max(1, Math.Round(nueva / celdasBandeja, 1, MidpointRounding.AwayFromZero)), "#,##0.0")
        End If
    End Sub

    Private Sub Button1_Click(sender As Object, e As EventArgs) Handles Button1.Click
        Dim nueva As Integer
        If Not Integer.TryParse(txtNuevaCantidad.Text, nueva) OrElse nueva <= 0 Then
            MsgBox("Debe ingresar una cantidad mayor que cero.", MsgBoxStyle.Exclamation, TITULO)
            txtNuevaCantidad.Focus()
            Exit Sub
        End If
        If nueva = cantidadActual Then
            MsgBox("La nueva cantidad es igual a la actual.", MsgBoxStyle.Exclamation, TITULO)
            txtNuevaCantidad.Focus()
            Exit Sub
        End If

        Try
            Dim mensaje As String = "¿Confirma cambiar la cantidad del lote " & txtLote.Text & " de " &
                                    Format(cantidadActual, "###,###,##0") & " a " & Format(nueva, "###,###,##0") & " plantas?"
            Dim estilo As MsgBoxStyle = MsgBoxStyle.YesNo Or MsgBoxStyle.Question
            Dim maximo As Integer = 0
            If nueva > cantidadActual AndAlso ExcedeMaximoDiario(nueva - cantidadActual, maximo) Then
                mensaje = "ATENCIÓN: con este cambio se excede el máximo diario de " & Format(maximo, "###,###,##0") &
                          " plantas para el " & fechaInicio.ToString("dd-MM-yyyy") & "." & vbCrLf & vbCrLf & mensaje
                estilo = MsgBoxStyle.YesNo Or MsgBoxStyle.Exclamation
            End If
            If MsgBox(mensaje, estilo, TITULO) <> MsgBoxResult.Yes Then Exit Sub

            open()
            Using cmd As SqlCommand = connection.CreateCommand()
                cmd.CommandText = "[vivero].[SP_ActualizaCantidadLote]"
                cmd.CommandType = CommandType.StoredProcedure
                cmd.Parameters.Add("@NumLote", SqlDbType.Int).Value = CInt(txtLote.Text)
                cmd.Parameters.Add("@Cantidad", SqlDbType.Int).Value = nueva
                cmd.Parameters.Add("@Usuario", SqlDbType.VarChar, 10).Value = gUSER
                cmd.ExecuteNonQuery()
            End Using
            Me.DialogResult = DialogResult.OK
        Catch ex As SqlException
            MsgBox("No se pudo modificar la cantidad." & vbCrLf & ex.Message, MsgBoxStyle.Critical, TITULO)
        Finally
            close_conexion()
        End Try
    End Sub

    ' Se consulta solo por el aumento: el total del día ya incluye la cantidad actual del lote.
    Private Function ExcedeMaximoDiario(ByVal aumento As Integer, ByRef maximo As Integer) As Boolean
        open()
        Try
            Using cmd As SqlCommand = connection.CreateCommand()
                cmd.CommandText = "SP_Valida_Maximo_Pedidos_FechaInicio"
                cmd.CommandType = CommandType.StoredProcedure
                cmd.Parameters.Add("@FechaInicio", SqlDbType.Date).Value = fechaInicio
                cmd.Parameters.Add("@NuevoPedido", SqlDbType.Int).Value = aumento
                Using dr As SqlDataReader = cmd.ExecuteReader()
                    If dr.Read() AndAlso Not IsDBNull(dr(1)) Then
                        maximo = Convert.ToInt32(dr(1))
                        Return Convert.ToInt32(dr(0)) = 0
                    End If
                End Using
            End Using
        Finally
            close_conexion()
        End Try
        Return False
    End Function

    Private Sub Button2_Click(sender As Object, e As EventArgs) Handles Button2.Click
        Me.Close()
    End Sub
End Class
