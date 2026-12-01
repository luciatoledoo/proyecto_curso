# Guion de la defensa · Entrega 1 · Equipo XX

Duración: **15 minutos** (≈12 de exposición + 3 de preguntas). Fecha: 16-12-2026.
Regla de oro: **las 6 personas hablan**, nadie lee diapositivas y todos se saben la chuleta de abajo (el profesor pregunta a cualquiera).

## Reparto (ajustadlo a vuestro gusto)

| Min | Bloque | Quién | Qué decir (idea clave) | Qué enseñar |
| --- | --- | --- | --- | --- |
| 0:00–1:30 | Problema y calidad del origen | Persona 1 | AlbaMarket decide con extractos sueltos. El origen está sucio: 47 tipos de incidencia y 129.067 registros afectados. El más grave: 51.164 pedidos con fecha de relleno 2026-06-30. | Resumen ejecutivo (pág. 2) |
| 1:30–4:00 | Arquitectura y ER | Persona 2 | Tres capas: staging (todo TEXT, recibe cualquier fichero), core (tipado, PK/FK/CHECK), analytics (vistas con las definiciones de negocio). Recorrer el ER: pedido → líneas → producto → categoría. | Diagrama ER |
| 4:00–6:00 | Limpieza y reproducibilidad | Persona 3 | Tres principios: nada se borra en silencio (dq_issues), un valor no creíble pasa a NULL y la fila se queda, solo se excluyen clones. 04 antes que 05 a propósito. Pipeline idempotente. | Tabla §6 + ejecutar `07` bloque B (todo 0) |
| 6:00–8:00 | Insights de margen | Persona 4 | I1: todas las categorías por debajo del objetivo; electrónica 2,7 % frente a 11 %. I2: el descuento no compra volumen (10–20 % de descuento → 6,7 % de margen y menos unidades). | Tablas I1, I2 |
| 8:00–10:00 | Insights de cliente y operación | Persona 5 | I3: el 11,7 % de clientes premium aporta el 37,8 %. I4: Lentolog, 2,7 veces más lento y el 55 % de las devoluciones por retraso. I5: el 30 % de las transferencias no se cobra. | Tablas I3–I5 |
| 10:00–12:00 | Insights de tendencia y cierre | Persona 6 | I6: Moda devuelve el doble, por talla. I7: el negocio está plano; la falsa subida de junio de 2026 es la fecha de relleno. Qué pedimos a dirección (abajo). | I7 + recomendaciones |
| 12:00–15:00 | Preguntas | Todos | | |

**Cierre (Persona 6):** «Pediríamos a dirección tres cosas: poner un techo a los descuentos y revisar el precio de Electrónica y Ordenadores, renegociar o sustituir a Lentolog, y empujar la transferencia hacia Bizum o tarjeta. Y a sistemas: que corrijan la fecha por defecto de los pedidos.»

**Query en vivo (si el aula lo permite):** abrir pgAdmin, ejecutar el bloque I4 de `08_eda_insights.sql`. Tened capturas de reserva.

---

## Chuleta para preguntas (TODOS deben saberla)

### Arquitectura
- **¿Por qué staging es todo TEXT?** Para que el fichero cargue aunque traiga basura (−3, cadenas vacías, fechas raras). Si tipásemos ahí, la importación fallaría y no podríamos medir los errores.
- **¿Diferencia entre staging y core?** Staging es una copia fiel del fichero. Core son entidades limpias, con tipos, claves y reglas: es donde están las decisiones.
- **¿Para qué sirve analytics?** Para definir una sola vez qué es «venta» y qué es «margen». Así los insights y el dashboard calculan igual.

### Claves y relaciones (sabed explicar al menos una FK)
- `order_items.order_id → orders`: 1 pedido tiene de 1 a N líneas.
- `shipments.order_id` es FK **y** UNIQUE → 1 pedido tiene 0 o 1 envío.
- `returns.order_item_id` UNIQUE → una línea se devuelve como mucho una vez.
- `orders.customer_id` admite NULL: 3.621 pedidos apuntan a clientes inexistentes (`CUST-88…`). Conservamos el pedido porque la venta existió.
- `payments.order_id` sin UNIQUE: hoy es 1:1, pero un pedido podría tener reintentos de pago.

### Orden de los scripts
- 00 borra core y analytics (**no** staging, porque la importación no es SQL; si la borrase, el pipeline dejaría la base vacía).
- **04 (FK) antes que 05 (carga):** si una fila sucia se escapa de nuestras reglas, la base la rechaza al cargar. Es la prueba de que la limpieza funciona.
- Pasos: pipeline → `load_raw_data.py` → pipeline.

### Reglas de limpieza (sabed contar 2 o 3 con el número)
- **Pedidos repetidos:** 1.942 filas idénticas → DISTINCT.
- **Clones:** 959 clientes `CUST-77…` con el mismo email que otro y sin pedidos → excluidos. 144 productos `PRD-77…` con el SKU repetido → excluidos.
- **Cantidad:** −3, −1, 0 y 2.500 → se acepta de 1 a 100; si no, NULL y la línea queda no válida.
- **Precio:** fuera de 0,5×–1,5× el precio de lista (hay precios ×100) → NULL.
- **line_total:** se recalcula como cantidad × precio × (1 − dto), y el original se guarda en `line_total_reported`.
- **Coste centinela:** un producto de 17 € con coste de 2.500 € → coste NULL.
- **Fecha por defecto:** unos 250 pedidos al día, pero el 2026-06-30 tiene 51.164 y el 29 ninguno. Regla: un día con más de 10 veces la mediana diaria se marca `is_date_reliable = FALSE`.
- **Plazos de entrega** de 90, 140 y 220 días exactos, o negativos → NULL (se acepta de 0 a 30).
- **Total líneas no válidas:** 2,46 %.

### Insights: la query por dentro
- **Ingreso neto** = `line_total_clean × (1 − descuento del pedido)`. Con esto cuadra el 96,6 % de los totales del origen.
- **Margen** = ingreso neto − cantidad × `unit_cost`.
- **Venta reconocida** = estados paid, shipped, delivered y returned, dentro de 2023-01 a 2026-06. Los cancelados no cuentan.
- **I4** usa `v_carrier_performance`, que une shipments con returns por `order_id` y cuenta las devoluciones con motivo `delayed`.
- **I7:** si no filtramos `is_date_reliable`, parece que 2026 crece un 143 %. Es falso.

### Preguntas trampa probables
- *«¿Por qué no borrasteis las filas malas?»* Porque perderíamos información válida: la línea con un precio mal tiene un pedido, un cliente y un envío correctos. Ponemos NULL solo en el dato malo y lo registramos.
- *«¿Cómo sabéis que vuestros umbrales son buenos?»* Miramos la distribución (07, A6 y A9): los errores forman grupos separados (×0,1, ×10, ×100; 90/140/220 días). Además, son parámetros en 05 que se pueden cambiar, y `dq_issues` mide su impacto.
- *«¿Por qué las fechas de alta no se usan?»* En 7.575 de 8.000 clientes son posteriores a su primer pedido. No son fiables.
- *«¿Habéis usado SQLite?»* No, solo PostgreSQL.
