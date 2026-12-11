create or replace package body k_reporte is

  type ry_configuracion is record(
    tipo         t_reportes.tipo%type,
    consulta_sql t_reportes.consulta_sql%type);
  type y_cache_configuraciones is table of ry_configuracion index by varchar2(100);

  -- Solo configuracion; no almacena estadisticas, activacion ni permisos.
  vg_cache_configuraciones y_cache_configuraciones;

  procedure p_limpiar_cache is
    l_clave varchar2(100);
  begin
    l_clave := vg_cache_configuraciones.first;
    while l_clave is not null loop
      if dbms_lob.istemporary(vg_cache_configuraciones(l_clave).consulta_sql) = 1 then
        dbms_lob.freetemporary(vg_cache_configuraciones(l_clave).consulta_sql);
      end if;
      l_clave := vg_cache_configuraciones.next(l_clave);
    end loop;
    vg_cache_configuraciones.delete;
  end;

  function fl_obtener_configuracion(i_id_reporte in number)
    return ry_configuracion is
    l_clave         varchar2(100);
    l_id_reporte   t_reportes.id_reporte%type;
    l_configuracion ry_configuracion;
    l_consulta_sql  clob;
  begin
    if i_id_reporte is null then
      raise no_data_found;
    end if;
    l_clave := to_char(i_id_reporte,
                       'TM9',
                       q'[NLS_NUMERIC_CHARACTERS='.,']');
    if vg_cache_configuraciones.exists(l_clave) then
      -- La existencia del servicio y la activacion se verifican en cada llamada.
      select s.id_reporte
        into l_id_reporte
        from t_reportes s, t_operaciones o
       where o.id_operacion = s.id_reporte
         and o.activo = 'S'
         and s.id_reporte = i_id_reporte;
      return vg_cache_configuraciones(l_clave);
    end if;
  
    select s.tipo, s.consulta_sql
      into l_configuracion.tipo, l_consulta_sql
      from t_reportes s, t_operaciones o
     where o.id_operacion = s.id_reporte
       and o.activo = 'S'
       and s.id_reporte = i_id_reporte;
  
    -- Conserva una copia propia, no el localizador persistente de la tabla.
    if l_consulta_sql is not null then
      dbms_lob.createtemporary(l_configuracion.consulta_sql,
                               true,
                               dbms_lob.session);
      if dbms_lob.getlength(l_consulta_sql) > 0 then
        dbms_lob.copy(l_configuracion.consulta_sql,
                      l_consulta_sql,
                      dbms_lob.getlength(l_consulta_sql));
      end if;
    end if;
    vg_cache_configuraciones(l_clave) := l_configuracion;
    return l_configuracion;
  exception
    when others then
      if dbms_lob.istemporary(l_configuracion.consulta_sql) = 1 then
        dbms_lob.freetemporary(l_configuracion.consulta_sql);
      end if;
      raise;
  end;

  procedure lp_registrar_ejecucion(i_id_reporte in number) is
    pragma autonomous_transaction;
    l_id_reporte t_reportes.id_reporte%type;
  begin
    -- Intenta bloquear la fila sin esperar.
    select id_reporte
      into l_id_reporte
      from t_reportes
     where id_reporte = i_id_reporte
       for update nowait;
  
    -- Solo llega al UPDATE si obtuvo el lock.
    update t_reportes
       set cantidad_ejecuciones   = nvl(cantidad_ejecuciones, 0) + 1,
           fecha_ultima_ejecucion = sysdate
     where id_reporte = l_id_reporte;
  
    commit;
  exception
    when k_operacion.ex_registro_bloqueado then
      rollback;
    when no_data_found then
      rollback;
    when others then
      rollback;
  end;

  procedure p_registrar_sql_ejecucion(i_id_reporte in number,
                                      i_sql        in clob) is
    pragma autonomous_transaction;
    l_id_reporte t_reportes.id_reporte%type;
  begin
    -- Intenta bloquear la fila sin esperar.
    select id_reporte
      into l_id_reporte
      from t_reportes
     where id_reporte = i_id_reporte
       for update nowait;
  
    -- Solo llega al UPDATE si obtuvo el lock.
    update t_reportes
       set sql_ultima_ejecucion = i_sql
     where id_reporte = l_id_reporte;
  
    commit;
  exception
    when k_operacion.ex_registro_bloqueado then
      rollback;
    when no_data_found then
      rollback;
    when others then
      rollback;
  end;

  procedure p_crear_reporte(i_nombre                         in t_operaciones.nombre%type,
                            i_dominio                        in t_operaciones.dominio%type,
                            i_tipo                           in t_reportes.tipo%type default c_tipo_ad_hoc,
                            i_version_actual                 in t_operaciones.version_actual%type default '0.1.0',
                            i_tipo_implementacion            in t_operaciones.tipo_implementacion%type default k_operacion.c_tipo_implementacion_paquete,
                            i_nombre_programa_implementacion in t_operaciones.nombre_programa_implementacion%type default null,
                            i_detalle                        in t_operaciones.detalle%type default null,
                            i_parametros_automaticos         in t_operaciones.parametros_automaticos%type default null,
                            i_aplicaciones_permitidas        in t_operaciones.aplicaciones_permitidas%type default null,
                            i_consulta_sql                   in t_reportes.consulta_sql%type default null) is
    l_id_operacion t_operaciones.id_operacion%type;
  begin
    insert into t_operaciones
      (tipo,
       nombre,
       dominio,
       activo,
       detalle,
       version_actual,
       nivel_log,
       parametros_automaticos,
       tipo_implementacion,
       aplicaciones_permitidas,
       nombre_programa_implementacion)
    values
      (k_operacion.c_tipo_reporte,
       i_nombre,
       i_dominio,
       'S',
       i_detalle,
       nvl(i_version_actual, '0.1.0'),
       1,
       i_parametros_automaticos,
       nvl(i_tipo_implementacion, k_operacion.c_tipo_implementacion_paquete),
       i_aplicaciones_permitidas,
       i_nombre_programa_implementacion)
    returning id_operacion into l_id_operacion;
  
    insert into t_reportes
      (id_reporte, tipo, consulta_sql)
    values
      (l_id_operacion, nvl(i_tipo, c_tipo_ad_hoc), i_consulta_sql);
  end;

  procedure p_limpiar_historial is
  begin
    update t_reportes
       set cantidad_ejecuciones   = null,
           fecha_ultima_ejecucion = null,
           sql_ultima_ejecucion   = null;
  end;

  function f_tipo_reporte(i_id_reporte in number) return varchar2 is
    l_configuracion ry_configuracion;
  begin
    l_configuracion := fl_obtener_configuracion(i_id_reporte);
    return l_configuracion.tipo;
  exception
    when others then
      return null;
  end;

  function f_archivo_ok(i_contenido in blob,
                        i_formato   in varchar2 default null,
                        i_nombre    in varchar2 default null)
    return y_archivo is
    l_archivo y_archivo;
    l_formato varchar2(10);
  begin
    -- Inicializa archivo
    l_archivo := new y_archivo();
  
    l_formato := upper(nvl(i_formato,
                           k_util.f_valor_parametro('REPORTE_FORMATO_SALIDA_DEFECTO')));
  
    l_archivo.contenido := i_contenido;
    k_archivo.p_calcular_propiedades(l_archivo.contenido,
                                     l_archivo.checksum,
                                     l_archivo.tamano);
    l_archivo.nombre    := lower(nvl(i_nombre,
                                     k_sistema.f_valor_parametro_string(k_sistema.c_nombre_operacion) ||
                                     to_char(sysdate, '_YYYYMMDD_HH24MISS')));
    l_archivo.extension := lower(l_formato);
    l_archivo.tipo_mime := k_archivo.f_tipo_mime('EXTENSION_REPORTE',
                                                 l_formato);
  
    return l_archivo;
  end;

  function f_archivo_error(i_respuesta in y_respuesta,
                           i_formato   in varchar2 default null,
                           i_nombre    in varchar2 default null)
    return y_archivo is
    l_archivo y_archivo;
    l_formato varchar2(10);
  begin
    -- Inicializa archivo
    l_archivo := new y_archivo();
  
    l_formato := upper(nvl(i_formato,
                           k_util.f_valor_parametro('REPORTE_FORMATO_SALIDA_DEFECTO')));
  
    case l_formato
      when c_formato_pdf then
        -- PDF
        as_pdf.init;
        as_pdf.set_info(k_sistema.f_valor_parametro_string(k_sistema.c_nombre_operacion),
                        k_sistema.f_usuario);
        as_pdf.set_page_format('A4');
        as_pdf.set_page_orientation('PORTRAIT');
        as_pdf.set_margins(2.5, 3, 2.5, 3, 'cm');
        as_pdf.write('Código: ' || i_respuesta.codigo);
        as_pdf.write(utl_tcp.crlf);
        as_pdf.write('Mensaje: ' || i_respuesta.mensaje);
        if not k_sistema.f_es_produccion then
          as_pdf.write(utl_tcp.crlf);
          as_pdf.write('Mensaje BD: ' || i_respuesta.mensaje_bd);
          as_pdf.write(utl_tcp.crlf);
          as_pdf.write('Tipo Error: ' || i_respuesta.tipo_error);
          as_pdf.write(utl_tcp.crlf);
          as_pdf.write('Lugar: ' || i_respuesta.lugar);
        end if;
        l_archivo.contenido := as_pdf.get_pdf;
      
      when c_formato_docx then
        -- DOCX
        declare
          l_document  pls_integer;
          l_paragraph pls_integer;
        begin
          l_document  := zt_word.f_new_document;
          l_paragraph := zt_word.f_new_paragraph(p_doc_id => l_document,
                                                 p_text   => 'Código: ' ||
                                                             i_respuesta.codigo);
          l_paragraph := zt_word.f_new_paragraph(p_doc_id => l_document,
                                                 p_text   => 'Mensaje: ' ||
                                                             i_respuesta.mensaje);
          if not k_sistema.f_es_produccion then
            l_paragraph := zt_word.f_new_paragraph(p_doc_id => l_document,
                                                   p_text   => 'Mensaje BD: ' ||
                                                               i_respuesta.mensaje_bd);
            l_paragraph := zt_word.f_new_paragraph(p_doc_id => l_document,
                                                   p_text   => 'Tipo Error: ' ||
                                                               i_respuesta.tipo_error);
            l_paragraph := zt_word.f_new_paragraph(p_doc_id => l_document,
                                                   p_text   => 'Lugar: ' ||
                                                               i_respuesta.lugar);
          end if;
          l_archivo.contenido := zt_word.f_make_document(l_document);
        end;
      
      when c_formato_xlsx then
        -- XLSX
        as_xlsx.clear_workbook;
        as_xlsx.new_sheet('Error');
        as_xlsx.cell(1,
                     1,
                     'Código',
                     p_fontid => as_xlsx.get_font(p_name => 'Calibri',
                                                  p_bold => true));
        as_xlsx.cell(1,
                     2,
                     'Mensaje',
                     p_fontid => as_xlsx.get_font(p_name => 'Calibri',
                                                  p_bold => true));
        as_xlsx.cell(2, 1, i_respuesta.codigo);
        as_xlsx.cell(2, 2, i_respuesta.mensaje);
        if not k_sistema.f_es_produccion then
          as_xlsx.cell(1,
                       3,
                       'Mensaje BD',
                       p_fontid => as_xlsx.get_font(p_name => 'Calibri',
                                                    p_bold => true));
          as_xlsx.cell(1,
                       4,
                       'Tipo Error',
                       p_fontid => as_xlsx.get_font(p_name => 'Calibri',
                                                    p_bold => true));
          as_xlsx.cell(1,
                       5,
                       'Lugar',
                       p_fontid => as_xlsx.get_font(p_name => 'Calibri',
                                                    p_bold => true));
          as_xlsx.cell(2, 3, i_respuesta.mensaje_bd);
          as_xlsx.cell(2, 4, i_respuesta.tipo_error);
          as_xlsx.cell(2, 5, i_respuesta.lugar);
        end if;
        -- as_xlsx.set_column_width(2, 100);
        l_archivo.contenido := as_xlsx.finish;
      
      when c_formato_csv then
        -- CSV
        declare
          l_txt clob;
        begin
          l_txt := 'Código: ' || i_respuesta.codigo || utl_tcp.crlf ||
                   'Mensaje: ' || i_respuesta.mensaje;
          if not k_sistema.f_es_produccion then
            l_txt := l_txt || utl_tcp.crlf || 'Mensaje BD: ' ||
                     i_respuesta.mensaje_bd || utl_tcp.crlf ||
                     'Tipo Error: ' || i_respuesta.tipo_error ||
                     utl_tcp.crlf || 'Lugar: ' || i_respuesta.lugar;
          end if;
          l_archivo.contenido := k_util.clob_to_blob(l_txt);
        end;
      
      when c_formato_html then
        -- HTML
        k_html.p_inicializar;
        htp.htmlopen;
        htp.headopen;
        htp.p('<meta charset="utf-8">');
        htp.meta(null, c_meta_format, c_formato_pdf);
        htp.meta(null, c_meta_page_size, 'A4');
        htp.meta(null, c_meta_page_orientation, c_orientacion_vertical);
        htp.meta(null, 'author', k_sistema.f_usuario);
        htp.meta(null, 'description', '');
        htp.title(k_sistema.f_valor_parametro_string(k_sistema.c_nombre_operacion));
        htp.headclose;
        htp.bodyopen;
        htp.header(1, k_html.f_escapar_texto('Código'));
        htp.p('<p>' || k_html.f_escapar_texto(i_respuesta.codigo) ||
              '</p>');
        htp.header(1, k_html.f_escapar_texto('Mensaje'));
        htp.p('<p>' || k_html.f_escapar_texto(i_respuesta.mensaje) ||
              '</p>');
        if not k_sistema.f_es_produccion then
          htp.header(1, k_html.f_escapar_texto('Mensaje BD'));
          htp.p('<p>' || k_html.f_escapar_texto(i_respuesta.mensaje_bd) ||
                '</p>');
          htp.header(1, k_html.f_escapar_texto('Tipo Error'));
          htp.p('<p>' || k_html.f_escapar_texto(i_respuesta.tipo_error) ||
                '</p>');
          htp.header(1, k_html.f_escapar_texto('Lugar'));
          htp.p('<p>' || k_html.f_escapar_texto(i_respuesta.lugar) ||
                '</p>');
        end if;
        htp.bodyclose;
        htp.htmlclose;
        l_archivo.contenido := k_util.clob_to_blob(k_html.f_html);
      
      else
        raise_application_error(-20000, 'Formato de salida no soportado');
    end case;
  
    k_archivo.p_calcular_propiedades(l_archivo.contenido,
                                     l_archivo.checksum,
                                     l_archivo.tamano);
    l_archivo.nombre    := lower(nvl(i_nombre,
                                     k_sistema.f_valor_parametro_string(k_sistema.c_nombre_operacion) ||
                                     to_char(sysdate, '_YYYYMMDD_HH24MISS')));
    l_archivo.extension := lower(l_formato);
    l_archivo.tipo_mime := k_archivo.f_tipo_mime('EXTENSION_REPORTE',
                                                 l_formato);
  
    return l_archivo;
  end;

  function f_formato(i_parametros in y_parametros) return varchar2 is
  begin
    return upper(substr(nvl(k_operacion.f_valor_parametro_string(i_parametros,
                                                                 'formato'),
                            k_util.f_valor_parametro('REPORTE_FORMATO_SALIDA_DEFECTO')),
                        1,
                        10));
  
  exception
    when others then
      return upper(substr(k_util.f_valor_parametro('REPORTE_FORMATO_SALIDA_DEFECTO'),
                          1,
                          10));
  end;

  procedure p_agregar_encabezado_pie_pdf(i_encabezado1 in varchar2 default null,
                                         i_encabezado2 in varchar2 default null,
                                         i_encabezado3 in varchar2 default null,
                                         i_encabezado4 in varchar2 default null,
                                         i_pie1        in varchar2 default null,
                                         i_pie2        in varchar2 default null,
                                         i_page_nr     in number default null,
                                         i_page_count  in number default null) is
    c_font  constant varchar2(100) := 'helvetica';
    c_color constant varchar2(6) := '7f7f7f';
    --
    l_encabezado1  varchar2(300);
    l_encabezado2  varchar2(300);
    l_encabezado3  varchar2(300);
    l_encabezado4  varchar2(300);
    l_pie1         varchar2(300);
    l_pie2         varchar2(300);
    l_x            number;
    l_y_encabezado number;
    l_y_pie        number;
  begin
    l_encabezado1 := substr(i_encabezado1, 1, 300);
    l_encabezado2 := substr(i_encabezado2, 1, 300);
    l_encabezado3 := substr(nvl(i_encabezado3,
                                to_char(sysdate, 'DD/MM/YYYY HH24:MI:SS')),
                            1,
                            300);
    l_encabezado4 := substr(nvl(i_encabezado4, k_sistema.f_usuario), 1, 300);
    l_pie1        := substr(nvl(i_pie1,
                                k_sistema.f_valor_parametro_string(k_sistema.c_nombre_operacion)),
                            1,
                            300);
    l_pie2        := substr(nvl(i_pie2,
                                'Página ' || to_char(i_page_nr) || ' de ' ||
                                to_char(i_page_count)),
                            1,
                            300);
    --
    as_pdf.set_font(c_font, 8);
    as_pdf.set_color(c_color);
    --
    l_x            := as_pdf.get(as_pdf.c_get_margin_left);
    l_y_encabezado := as_pdf.get(as_pdf.c_get_page_height) -
                      (as_pdf.get(as_pdf.c_get_margin_top) / 1.1);
    l_y_pie        := as_pdf.get(as_pdf.c_get_margin_bottom) / 1.1;
    -- Encabezado
    as_pdf.horizontal_line(l_x,
                           l_y_encabezado,
                           as_pdf.get(as_pdf.c_get_page_width) -
                           (as_pdf.get(as_pdf.c_get_margin_left) +
                            as_pdf.get(as_pdf.c_get_margin_right)),
                           1,
                           c_color);
    --
    as_pdf.write(p_txt       => l_encabezado1,
                 p_x         => l_x,
                 p_y         => l_y_encabezado + 15,
                 p_alignment => 'left');
    as_pdf.write(p_txt       => l_encabezado2,
                 p_x         => l_x,
                 p_y         => l_y_encabezado + 5,
                 p_alignment => 'left');
    as_pdf.write(p_txt       => l_encabezado3,
                 p_x         => l_x,
                 p_y         => l_y_encabezado + 5,
                 p_alignment => 'right');
    as_pdf.write(p_txt       => l_encabezado4,
                 p_x         => l_x,
                 p_y         => l_y_encabezado + 15,
                 p_alignment => 'right');
    -- Pie
    as_pdf.horizontal_line(l_x,
                           l_y_pie,
                           as_pdf.get(as_pdf.c_get_page_width) -
                           (as_pdf.get(as_pdf.c_get_margin_left) +
                            as_pdf.get(as_pdf.c_get_margin_right)),
                           1,
                           c_color);
    --
    as_pdf.put_txt(l_x, l_y_pie - 13, l_pie1);
    as_pdf.put_txt(as_pdf.get(as_pdf.c_get_page_width) -
                   as_pdf.get(as_pdf.c_get_margin_right) -
                   as_pdf.str_len(l_pie2),
                   l_y_pie - 13,
                   l_pie2);
  end;

  function f_reporte_sql(i_consulta_sql in clob,
                         i_formato      in varchar2 default null)
    return y_archivo is
    l_rsp          y_respuesta;
    l_contenido    blob;
    l_formato      varchar2(10);
    l_consulta_sql t_reportes.consulta_sql%type;
  begin
    -- Inicializa respuesta
    l_rsp := new y_respuesta();
  
    l_consulta_sql := i_consulta_sql;
    l_formato      := upper(nvl(i_formato,
                                k_util.f_valor_parametro('REPORTE_FORMATO_SALIDA_DEFECTO')));
  
    case l_formato
      when c_formato_pdf then
        -- PDF
        declare
          l_cursor        pls_integer;
          l_col_cnt       pls_integer;
          l_desc_tab      dbms_sql.desc_tab2;
          l_columns       as_pdf.tp_columns;
          l_max_tab_width number;
        begin
          as_pdf.init;
          as_pdf.set_info(k_sistema.f_valor_parametro_string(k_sistema.c_nombre_operacion),
                          k_sistema.f_usuario);
          as_pdf.set_page_format('A4');
          as_pdf.set_page_orientation('LANDSCAPE');
          as_pdf.set_margins(1.27, 1.27, 1.27, 1.27, 'cm');
          as_pdf.set_font('helvetica', 8);
        
          l_cursor := dbms_sql.open_cursor;
          dbms_sql.parse(l_cursor, l_consulta_sql, dbms_sql.native);
          dbms_sql.describe_columns2(l_cursor, l_col_cnt, l_desc_tab);
        
          l_max_tab_width := as_pdf.get(as_pdf.c_get_page_width) -
                             as_pdf.get(as_pdf.c_get_margin_left) -
                             as_pdf.get(as_pdf.c_get_margin_right);
        
          l_columns := new as_pdf.tp_columns();
          for i in 1 .. l_col_cnt loop
            l_columns.extend;
            l_columns(l_columns.count).collabel := l_desc_tab(i).col_name;
            l_columns(l_columns.count).colwidth := round(l_max_tab_width /
                                                         l_col_cnt,
                                                         1);
          end loop;
        
          as_pdf.query2table(l_consulta_sql,
                             l_columns,
                             as_pdf.c_dft_colours);
          l_contenido := as_pdf.get_pdf;
        end;
      
      when c_formato_docx then
        -- DOCX
        declare
          l_document      pls_integer;
          l_table         pls_integer;
          l_cursor        pls_integer;
          l_row_cnt       pls_integer;
          l_col_cnt       pls_integer;
          l_row_counter   pls_integer;
          l_page          zt_word.r_page;
          l_desc_tab      dbms_sql.desc_tab2;
          l_columns_width varchar2(4000);
          l_buffer        varchar2(32767);
        begin
          l_document           := zt_word.f_new_document;
          l_page               := zt_word.f_get_default_page(l_document);
          l_page.orientation   := 'landscape';
          l_page.margin_top    := 720; -- 1.27 cm
          l_page.margin_bottom := 720; -- 1.27 cm
          l_page.margin_left   := 720; -- 1.27 cm
          l_page.margin_right  := 720; -- 1.27 cm
          zt_word.p_set_default_page(l_document, l_page);
        
          -- Obtiene la cantidad total de registros de la consulta
          execute immediate 'SELECT COUNT(*) FROM (' || l_consulta_sql || ')'
            into l_row_cnt;
        
          l_cursor := dbms_sql.open_cursor;
          dbms_sql.parse(l_cursor, l_consulta_sql, dbms_sql.native);
          dbms_sql.describe_columns2(l_cursor, l_col_cnt, l_desc_tab);
        
          for i in 1 .. l_col_cnt loop
            dbms_sql.define_column(l_cursor, i, l_buffer, 32767);
            if i > 1 then
              l_columns_width := l_columns_width || ',';
            end if;
            l_columns_width := l_columns_width || '0';
          end loop;
        
          -- Crea una tabla con la cantidad calculada de filas y columnas
          l_table := zt_word.f_new_table(p_doc_id        => l_document,
                                         p_rows          => l_row_cnt + 1,
                                         p_columns       => l_col_cnt,
                                         p_columns_width => l_columns_width);
        
          -- Define los encabezados en la primera fila de la tabla
          for i in 1 .. l_col_cnt loop
            zt_word.p_table_cell(p_doc_id           => l_document,
                                 p_table_id         => l_table,
                                 p_row              => 1,
                                 p_column           => i,
                                 p_alignment_h      => 'LEFT',
                                 p_font             => zt_word.f_font(p_font_size => 9,
                                                                      p_bold      => true),
                                 p_background_color => 'CCCCCC',
                                 p_text             => l_desc_tab(i).col_name);
          end loop;
        
          l_row_cnt := dbms_sql.execute(l_cursor);
        
          -- Define los campos a partir de la segunda fila de la tabla
          l_row_counter := 1;
          loop
            exit when dbms_sql.fetch_rows(l_cursor) = 0;
            l_row_counter := l_row_counter + 1;
            for i in 1 .. l_col_cnt loop
              if l_desc_tab(i).col_type in (dbms_types.typecode_blob) then
                l_buffer := null;
              else
                dbms_sql.column_value(l_cursor, i, l_buffer);
              end if;
              l_buffer := replace(l_buffer, '<', '&lt;');
              l_buffer := replace(l_buffer, '>', '&gt;');
              l_buffer := replace(l_buffer, '&', '&amp;');
              l_buffer := replace(l_buffer, '"', '&quot;');
              l_buffer := replace(l_buffer, '''', '&apos;');
              l_buffer := k_cadena.f_reemplazar_acentos(l_buffer);
              l_buffer := nvl(l_buffer, ' ');
              zt_word.p_table_cell(p_doc_id      => l_document,
                                   p_table_id    => l_table,
                                   p_row         => l_row_counter,
                                   p_column      => i,
                                   p_alignment_h => 'LEFT',
                                   p_font        => zt_word.f_font(p_font_size => 9),
                                   p_text        => l_buffer);
            end loop;
          end loop;
        
          dbms_sql.close_cursor(l_cursor);
        
          l_contenido := zt_word.f_make_document(l_document);
        end;
      
      when c_formato_xlsx then
        -- XLSX
        as_xlsx.clear_workbook;
        as_xlsx.query2sheet(l_consulta_sql);
        l_contenido := as_xlsx.finish;
      
      when c_formato_csv then
        -- CSV
        csv.generate_clob(l_consulta_sql);
        l_contenido := k_util.clob_to_blob(csv.get_clob);
      
      when c_formato_html then
        -- HTML
        declare
          l_table clob;
        begin
          l_table := k_html.f_query2table(l_consulta_sql);
          --
          k_html.p_inicializar;
          htp.htmlopen;
          htp.headopen;
          htp.p('<meta charset="utf-8">');
          htp.meta(null, c_meta_format, c_formato_pdf);
          htp.meta(null, c_meta_page_size, 'A4');
          htp.meta(null, c_meta_page_orientation, c_orientacion_horizontal);
          htp.meta(null, 'author', k_sistema.f_usuario);
          htp.meta(null, 'description', '');
          htp.title(k_sistema.f_valor_parametro_string(k_sistema.c_nombre_operacion));
          htp.headclose;
          htp.bodyopen;
          --
          k_html.p_print(nvl(l_table, '&' || 'nbsp;'));
          --
          htp.bodyclose;
          htp.htmlclose;
          l_contenido := k_util.clob_to_blob(k_html.f_html);
        end;
      
    end case;
  
    return f_archivo_ok(l_contenido, l_formato);
  exception
    when k_operacion.ex_error_parametro then
      return f_archivo_error(l_rsp, l_formato);
    when k_operacion.ex_error_general then
      return f_archivo_error(l_rsp, l_formato);
    when others then
      k_operacion.p_respuesta_excepcion(l_rsp,
                                        utl_call_stack.error_number(1),
                                        utl_call_stack.error_msg(1),
                                        dbms_utility.format_error_stack);
      return f_archivo_error(l_rsp, l_formato);
  end;

  function f_reporte_sql(i_id_reporte in number,
                         i_parametros in y_parametros) return y_archivo is
    l_rsp          y_respuesta;
    l_formato      varchar2(10);
    l_configuracion     ry_configuracion;
    l_consulta_sql t_reportes.consulta_sql%type;
  begin
    -- Inicializa respuesta
    l_rsp := new y_respuesta();
  
    l_rsp.lugar := 'Buscando datos del reporte';
    begin
      l_configuracion := fl_obtener_configuracion(i_id_reporte);
      l_consulta_sql  := l_configuracion.consulta_sql;
    exception
      when no_data_found then
        k_operacion.p_respuesta_error(l_rsp,
                                      k_operacion.c_error_parametro,
                                      'Reporte inexistente o inactivo');
        raise k_operacion.ex_error_parametro;
    end;
  
    l_rsp.lugar := 'Validando parámetros';
    l_formato   := f_formato(i_parametros);
  
    if l_consulta_sql is null then
      k_operacion.p_respuesta_error(l_rsp,
                                    k_operacion.c_error_general,
                                    'Consulta SQL no definida');
      raise k_operacion.ex_error_parametro;
    end if;
  
    l_consulta_sql := 'SELECT * FROM (' || l_consulta_sql || ')' ||
                      k_operacion.f_filtros_sql(i_parametros);
  
    -- Registra SQL
    k_sistema.p_definir_parametro_clob(k_operacion.c_sql_ejecucion,
                                       l_consulta_sql);
    p_registrar_sql_ejecucion(i_id_reporte, l_consulta_sql);
  
    return f_reporte_sql(l_consulta_sql, l_formato);
  exception
    when k_operacion.ex_error_parametro then
      return f_archivo_error(l_rsp, l_formato);
    when k_operacion.ex_error_general then
      return f_archivo_error(l_rsp, l_formato);
    when others then
      k_operacion.p_respuesta_excepcion(l_rsp,
                                        utl_call_stack.error_number(1),
                                        utl_call_stack.error_msg(1),
                                        dbms_utility.format_error_stack);
      return f_archivo_error(l_rsp, l_formato);
  end;

  function lf_procesar_reporte_principal(i_id_reporte in number,
                                         i_parametros in clob,
                                         i_contexto   in clob default null,
                                         i_version    in varchar2 default null)
    return y_respuesta is
    l_rsp                 y_respuesta;
    l_prms                y_parametros;
    l_ctx                 y_parametros;
    l_archivo             y_archivo;
    l_configuracion       ry_configuracion;
    l_operacion           k_operacion.ry_configuracion;
    l_tipo_implementacion t_operaciones.tipo_implementacion%type;
    l_tipo_reporte        t_reportes.tipo%type;
    l_consulta_sql        t_reportes.consulta_sql%type;
    l_sentencia           clob;
  begin
    -- Inicializa respuesta
    l_rsp := new y_respuesta();
  
    l_rsp.lugar := 'Buscando datos del reporte';
    begin
      l_configuracion       := fl_obtener_configuracion(i_id_reporte);
      l_operacion           := k_operacion.f_configuracion(i_id_reporte);
      l_tipo_implementacion := l_operacion.tipo_implementacion;
      l_tipo_reporte        := l_configuracion.tipo;
      l_consulta_sql        := l_configuracion.consulta_sql;
    exception
      when no_data_found then
        k_operacion.p_respuesta_error(l_rsp,
                                      k_operacion.c_servicio_no_implementado,
                                      'Reporte inexistente o inactivo');
        raise k_operacion.ex_error_parametro;
    end;
  
    l_rsp.lugar := 'Procesando parámetros del reporte';
    begin
      l_prms := k_operacion.f_procesar_parametros(i_id_reporte,
                                                  i_parametros,
                                                  i_version);
    exception
      when others then
        k_operacion.p_respuesta_error(l_rsp,
                                      k_operacion.c_error_parametro,
                                      case
                                      k_error.f_tipo_excepcion(utl_call_stack.error_number(1)) when
                                      k_error.c_user_defined_error then
                                      utl_call_stack.error_msg(1) when
                                      k_error.c_oracle_predefined_error then
                                      k_error.f_mensaje_error(k_operacion.c_error_parametro) end,
                                      dbms_utility.format_error_stack);
        raise k_operacion.ex_error_parametro;
    end;
  
    l_rsp.lugar := 'Procesando contexto';
    begin
      l_ctx := k_operacion.f_procesar_parametros(k_operacion.c_id_operacion_contexto,
                                                 i_contexto);
    exception
      when others then
        k_operacion.p_respuesta_error(l_rsp,
                                      k_operacion.c_error_parametro,
                                      case
                                      k_error.f_tipo_excepcion(utl_call_stack.error_number(1)) when
                                      k_error.c_user_defined_error then
                                      utl_call_stack.error_msg(1) when
                                      k_error.c_oracle_predefined_error then
                                      k_error.f_mensaje_error(k_operacion.c_error_parametro) end,
                                      dbms_utility.format_error_stack);
        raise k_operacion.ex_error_parametro;
    end;
  
    l_rsp.lugar := 'Definiendo parámetros en la sesión';
    k_operacion.p_definir_parametros(i_id_reporte, l_ctx);
    k_sistema.p_definir_parametro_string(k_sistema.cg_contexto, i_contexto);
  
    l_rsp.lugar := 'Validando permiso por aplicación';
    if k_sistema.f_id_aplicacion is not null and
       k_util.f_valor_parametro('VALIDACION_PERMISO_APLICACION') = 'S' then
      if not k_operacion.f_validar_permiso_aplicacion(k_sistema.f_id_aplicacion,
                                                      i_id_reporte) then
        k_operacion.p_respuesta_error(l_rsp,
                                      k_operacion.c_error_permiso,
                                      k_error.f_mensaje_error(k_operacion.c_error_permiso),
                                      console.format('id_aplicacion=[%s], id_operacion=[%s]',
                                                     k_sistema.f_id_aplicacion,
                                                     i_id_reporte));
        raise k_operacion.ex_error_general;
      end if;
    end if;
  
    l_rsp.lugar := 'Validando permiso por usuario';
    if k_sistema.f_id_usuario is not null and
       k_util.f_valor_parametro('VALIDACION_PERMISO_USUARIO') = 'S' then
      if not
          k_autorizacion.f_validar_permiso(k_sistema.f_id_usuario,
                                           k_operacion.f_id_permiso(i_id_reporte),
                                           null,
                                           k_sistema.f_id_entidad,
                                           k_entidad.f_grupo_usuario(k_sistema.f_id_entidad,
                                                                     k_sistema.f_id_usuario)) then
        k_operacion.p_respuesta_error(l_rsp,
                                      k_operacion.c_error_permiso,
                                      k_error.f_mensaje_error(k_operacion.c_error_permiso),
                                      console.format('id_permiso=[%s], id_usuario=[%s], id_entidad=[%s], grupo=[%s]',
                                                     k_operacion.f_id_permiso(i_id_reporte),
                                                     k_sistema.f_id_usuario,
                                                     k_sistema.f_id_entidad,
                                                     k_entidad.f_grupo_usuario(k_sistema.f_id_entidad,
                                                                               k_sistema.f_id_usuario)));
        raise k_operacion.ex_error_general;
      end if;
    end if;
  
    if l_tipo_reporte = c_tipo_consulta then
      -- CONSULTA
      l_archivo := f_reporte_sql(i_id_reporte, l_prms);
    
    else
      l_rsp.lugar := 'Construyendo sentencia';
      if l_tipo_implementacion in
         (k_operacion.c_tipo_implementacion_paquete,
          k_operacion.c_tipo_implementacion_funcion) then
        l_sentencia := 'BEGIN :1 := ' ||
                       k_operacion.f_nombre_programa(i_id_reporte,
                                                     i_version) ||
                       '(:2); END;';
      elsif l_tipo_implementacion =
            k_operacion.c_tipo_implementacion_bloque then
        l_sentencia := 'DECLARE ' || l_consulta_sql || ' BEGIN :1 := ' ||
                       k_operacion.f_nombre_programa(i_id_reporte,
                                                     i_version) ||
                       '(:2); END;';
      end if;
    
      -- Registra SQL
      k_sistema.p_definir_parametro_clob(k_operacion.c_sql_ejecucion,
                                         l_sentencia);
      p_registrar_sql_ejecucion(i_id_reporte, l_sentencia);
    
      l_rsp.lugar := 'Procesando reporte';
      begin
        if k_operacion.f_tipo_argumento_parametros(i_id_reporte, i_version) =
           'Y_LISTA_PARAMETROS' then
          execute immediate l_sentencia
            using out l_archivo, in new y_lista_parametros(i_parametros => l_prms);
        else
          execute immediate l_sentencia
            using out l_archivo, in l_prms;
        end if;
      exception
        when k_operacion.ex_servicio_no_implementado then
          k_operacion.p_respuesta_error(l_rsp,
                                        k_operacion.c_servicio_no_implementado,
                                        'Servicio no implementado',
                                        dbms_utility.format_error_stack);
          raise k_operacion.ex_error_general;
        when others then
          k_operacion.p_respuesta_error(l_rsp,
                                        k_operacion.c_error_general,
                                        case
                                        k_error.f_tipo_excepcion(utl_call_stack.error_number(1)) when
                                        k_error.c_user_defined_error then
                                        utl_call_stack.error_msg(1) when
                                        k_error.c_oracle_predefined_error then
                                        'Error al procesar servicio' end,
                                        dbms_utility.format_error_stack);
          raise k_operacion.ex_error_general;
      end;
    
    end if;
  
    l_rsp.datos := l_archivo;
  
    if l_rsp.codigo <> k_operacion.c_ok then
      raise k_operacion.ex_error_general;
    end if;
  
    k_operacion.p_respuesta_ok(l_rsp, l_rsp.datos);
    return l_rsp;
  exception
    when k_operacion.ex_error_parametro then
      return l_rsp;
    when k_operacion.ex_error_general then
      return l_rsp;
    when others then
      k_operacion.p_respuesta_excepcion(l_rsp,
                                        utl_call_stack.error_number(1),
                                        utl_call_stack.error_msg(1),
                                        dbms_utility.format_error_stack);
      return l_rsp;
  end;

  function f_procesar_reporte_principal(i_id_reporte        in number,
                                        i_parametros        in clob,
                                        i_contexto          in clob default null,
                                        i_version           in varchar2 default null,
                                        i_eliminar_contexto in boolean default false)
    return y_respuesta is
    l_rsp    y_respuesta;
    l_id_log t_operacion_logs.id_operacion_log%type;
  begin
    -- Inicializa parámetros de la sesión
    k_sistema.p_inicializar_parametros;
    -- Configura modificación (control de auditoría)
    k_sistema.p_configurar_modificacion(pin_aplicacion => k_operacion.c_aplicacion_reporte);
    -- Registra ejecución
    lp_registrar_ejecucion(i_id_reporte);
    -- Registra log con datos de entrada
    k_operacion.p_registrar_log(l_id_log,
                                i_id_reporte,
                                i_parametros,
                                null,
                                null,
                                i_contexto,
                                i_version);
    -- Procesa reporte
    l_rsp := lf_procesar_reporte_principal(i_id_reporte,
                                           i_parametros,
                                           i_contexto,
                                           i_version);
    --
    l_rsp.mensaje := replace(l_rsp.mensaje,
                             k_operacion.c_id_log,
                             to_char(l_id_log));
    -- Registra log con datos de entrada y salida
    k_operacion.p_registrar_log(l_id_log,
                                i_id_reporte,
                                i_parametros,
                                l_rsp.codigo,
                                l_rsp.to_json,
                                i_contexto,
                                i_version);
    -- Elimina parámetros de la sesión
    if i_eliminar_contexto then
      k_sistema.p_eliminar_parametros;
    end if;
    --
    return l_rsp;
  end;

  function f_procesar_reporte(i_id_reporte in number,
                              i_parametros in clob,
                              i_contexto   in clob default null,
                              i_version    in varchar2 default null)
    return clob is
    pragma autonomous_transaction;
    l_rsp y_respuesta;
  begin
    -- Procesa reporte
    l_rsp := f_procesar_reporte_principal(i_id_reporte,
                                          i_parametros,
                                          i_contexto,
                                          i_version,
                                          true);
    --
    if l_rsp.codigo = k_operacion.c_ok then
      commit;
    else
      rollback;
    end if;
    --
    return l_rsp.to_json;
  end;

  function f_procesar_reporte(i_nombre     in varchar2,
                              i_dominio    in varchar2,
                              i_parametros in clob,
                              i_contexto   in clob default null,
                              i_version    in varchar2 default null)
    return clob is
    pragma autonomous_transaction;
    l_rsp        y_respuesta;
    l_id_reporte t_reportes.id_reporte%type;
  begin
    -- Busca reporte
    l_id_reporte := k_operacion.f_id_operacion(k_operacion.c_tipo_reporte,
                                               i_nombre,
                                               i_dominio);
    -- Procesa reporte
    l_rsp := f_procesar_reporte_principal(l_id_reporte,
                                          i_parametros,
                                          i_contexto,
                                          i_version,
                                          true);
    --
    if l_rsp.codigo = k_operacion.c_ok then
      commit;
    else
      rollback;
    end if;
    --
    return l_rsp.to_json;
  end;

end;
/
