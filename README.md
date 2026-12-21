> **Fork:** este repositorio es un fork del código original [fregie/pho](https://github.com/fregie/pho), realizado el 20 de diciembre de 2026. Sobre el original se ha añadido la traducción completa al español y se ha eliminado cualquier telemetría, analítica, informes de fallos, comprobación de actualizaciones y configuración remota: la aplicación solo se conecta con el almacenamiento que configure el usuario.
>
> — Ángel
>
> **wdFotos 1.0.9:** Nube → Telegram se autorrepara desde el propio Telegram: si el índice local está vacío o faltan previews, la app reconstruye índice y previews internas desde el historial del chat destino (getChatHistory), reconociendo las subidas por su nombre opaco y emparejando cada original con su mensaje de preview anterior, que se descarga y descifra. La entrada del índice se guarda siempre tras subir aunque la preview falle, y el diagnóstico de la vista muestra el último error en español con botón de reconstrucción. La subida es fiel al archivo seleccionado: se verifica el tamaño contra MediaStore y, si la copia en caché de photo_manager no coincide, se limpia y se reintenta o se falla en visible en vez de subir otro archivo; la preview de imágenes se genera desde el propio archivo verificado. Incluye todo lo de la 1.0.8.
>
> **wdFotos 1.0.8:** el índice de Telegram guarda el chat real del mensaje confirmado y la vía de subida (cuenta o bot), para que la preview interna unida a chat+mensaje y la apertura/descifrado apunten siempre al mensaje correcto; la regeneración de previews prueba ambas formas del identificador y la vista no cachea fallos. Incluye todo lo de la 1.0.7, cuya APK no llegó a Dropbox.
>
> **wdFotos 1.0.7:** la preview de cada archivo subido a Telegram se guarda internamente en la app (soporte privado, `telegram_previews/tg_<chat>_<mensaje>.jpg`, unida al identificador del archivo) y se muestra en Nube → Telegram; si falta en este dispositivo se regenera sola al abrir la vista (copia local, vista previa de Telegram u original reducido). Con URL WebDAV especificada, el índice y las previews se guardan en esa ruta (`telegram_previews/` junto al JSON) y otro dispositivo los descarga a su caché interna al sincronizar. La vista de Telegram muestra un diagnóstico con las entradas del índice y las previews presentes.
>
> **wdFotos 1.0.6:** la previsualización de Telegram en Nube regenera las miniaturas que falten desde la vista previa subida y el índice se relee siempre; fuera el mensaje en chino al abrir; la barra de acciones de selección ya no se queda fija sobre las pestañas; y botón «Swipe para borrar» también al elegir carpeta local en Sincronizar, a la izquierda de «Elegir».
>
> **wdFotos 1.0.5:** Nube muestra lo subido a Telegram con selector de fuente (nube actual / Telegram) e índice local JSON con miniaturas; tocar una entrada descarga y abre el original (vídeo tras descarga completa, descifrando si va cifrado); botón para subir el índice a WebDAV; selector de destino con «50 últimos canales, grupos y usuarios utilizados» y opción de ver todos; subidas sin ningún texto; y modo «Swipe para borrar» en Inicio, Local, Nube y álbumes (izquierda borra, derecha guarda, confirmación final antes de borrar).
>
> **wdFotos 1.0.4:** destino de subida de Telegram elegible entre grupos y canales con buscador; nombres opacos en Telegram (`<aleatorio>.bin`, sin nombre original, extensión real ni pie con pistas; la correspondencia vive solo en el histórico local/WebDAV y descifrar fuera sigue siendo el formato WDF1); la pestaña Nube muestra el histórico local de Telegram sin necesidad de réplica WebDAV; y copia completa cifrada `.wdfotos` (ajustes, nubes, secretos, histórico y sesión de Telegram) protegida con contraseña para reinstalar sin volver a iniciar sesión. Ese archivo equivale a acceso total a la cuenta: guardarlo como una contraseña.
>
> **wdFotos 1.0.3:** corrección de «Conectar cuenta» de Telegram (el bucle de recepción bloqueaba el envío de parámetros/teléfono) con mensajes visibles si faltan api_id/api_hash, y calendario mensual de verdad en Inicio.
>
> **wdFotos 1.0.2:** Telegram también como cliente de cuenta (TDLib, teléfono + código, hasta 2 GB por archivo; api_id/api_hash se crean en my.telegram.org y se guardan solo en el dispositivo), nombre de la nube en la información de cada foto y modos de Inicio secciones/cuadrícula/mosaico/calendario.

<br/><br/><p align="center">
<img src="assets/icon/pho_icon.png" width="150">
</p>
<h3 align="center">
Pho - una aplicación sin servidor para ver y subir fotos
</h3>
<p align="center">
  <img src="https://github.com/fregie/pho/actions/workflows/go_test.yml/badge.svg">
</p>
<p align="center">
  <a href="README.md">Español</a> | <a href="README_EN.md">English</a>
</p>

### Instalación

**Versión de código abierto** (solo APK de Android):
- [Descargar APK](https://github.com/fregie/pho/releases) — solo SMB / WebDAV / NFS, sin funciones Pro

**Versión Pro** (todas las funciones, de pago):
- [App Store](https://apps.apple.com/cn/app/pho-%E5%90%8C%E6%AD%A5%E7%85%A7%E7%89%87%E5%88%B0nas-%E7%BD%91%E7%9B%98/id6451428709) — versión iOS, con cifrado AES, subida en paralelo, filtros, Baidu Netdisk, etc.
- [Google Play](https://play.google.com/store/apps/details?id=com.fregie.pho) — versión Android, con cifrado AES, subida en paralelo, filtros, Baidu Netdisk, etc.

> El repositorio de código abierto solo ofrece la descarga de la APK. Los usuarios de iOS deben ir a la App Store y los de Android a Google Play para descargar la versión Pro (permite probar gratis las funciones básicas antes de comprar la Pro).

### Presentación
El objetivo de esta aplicación es sustituir la galería de fotos que trae el teléfono y poder sincronizar las fotos con un almacenamiento en red.
Su función es sencilla: ver fotos y sincronizarlas con el almacenamiento en red, buscando una experiencia excelente.

### Funciones
* Ver fotos locales
* Ver fotos en la nube
* Sincronización incremental de fotos a la nube
* Sincronización periódica en segundo plano
* Sin base de datos, sin servidor
* Estructura de carpetas del almacenamiento en la nube organizada por fecha

### Almacenamiento en red compatible
- [x] Samba
- [x] WebDAV
- [x] NFS
- [ ] Aliyun Drive
- [ ] OneDrive
- [ ] Google Drive
- [ ] Google Photos

### Diferencias con la versión Pro
Este repositorio es la versión de código abierto de Pho y solo incluye las funciones esenciales de visualización y sincronización de fotos. Las siguientes funciones solo están en la versión Pro (no son de código abierto):

- Subida con cifrado AES (AES-128-CFB y AES-256-GCM, reproducción de vídeo cifrado con Range)
- Ajuste de subida en paralelo (varios archivos a la vez)
- Filtro de archivos (filtrar la sincronización por tipo, fecha, etc.)
- Configuración de la estructura de carpetas (organización `YYYY/MM/DD` o `YYYYMMDD`)
- Color de tema personalizado
- Compatibilidad con Baidu Netdisk

La versión de código abierto solo admite tres tipos de almacenamiento en red: Samba, WebDAV y NFS.

La versión Pro está en la App Store y en Google Play: [App Store](https://apps.apple.com/cn/app/id6451428709) / [Google Play](https://play.google.com/store/apps/details?id=com.fregie.pho)

### Capturas de pantalla
<p align="left">
<img src="assets/screenshot/screenshot_local.png" width="220" alt="Galería local">
<img src="assets/screenshot/screenshot_cloud.png" width="220" alt="Galería en la nube">
<img src="assets/screenshot/screenshot_sync.png" width="220" alt="Página de sincronización">
<img src="assets/screenshot/screenshot_view.png" width="220" alt="Ver foto">
</p>

### Hoja de ruta
- [x] Ampliar y reducir imágenes
- [x] Subir y ver vídeos
- [x] Compatibilidad con NFS
- [x] Compatibilidad con iOS
- [ ] Compatibilidad con escritorio
- [x] Compatibilidad con chino
- [x] Compatibilidad con español

### Compilación
#### Requisitos
- Flutter: 3.41.4 (stable), Dart: 3.11.1
- Go: 1.25 (toolchain go1.25.4)
- JDK: 17
- Android SDK: compileSdk 36
- Android NDK: para compilar el servidor Go incrustado (gomobile bind)
- protoc + complementos: protoc-gen-go@v1.27.1, protoc-gen-go-grpc@v1.1.0, protoc_plugin@21.1.2 (Dart)

#### Pasos de compilación
```bash
# 1. Generar el código protobuf (Go + Dart)
make prebuild      # instalar los complementos de protoc
make protobuf

# 2. Compilar el servidor Go incrustado
make server-aar     # Android: android/app/libs/server.aar (necesita gomobile)
make server-ios     # iOS: ios/Frameworks/RUN.xcframework
make server-linux   # Linux: linux/lib/run.so
make server-windows # Windows: windows/lib/run.dll

# 3. Compilar la aplicación Flutter
make apk           # APK de Android
make ipa           # IPA de iOS

# 4. Ejecutar las pruebas (necesita Docker para los contenedores de prueba SMB/WebDAV/NFS)
make test
```

> Nota: `flutter run` no compila automáticamente `android/app/libs/server.aar`; hay que ejecutar antes `make server-aar`, o el servidor Go no podrá arrancar.

### Contribuir
Gracias por todos los comentarios positivos.

Hay bastantes peticiones para este proyecto, pero una sola persona tiene la energía limitada; si te interesa, eres bienvenido a participar.

Puedes responder en un issue para hablar, ayudar con alguna función o enviar tu pull request.

### Lógica de almacenamiento de archivos
Con la lógica más sencilla posible: la estructura de carpetas es por fecha y el nombre de archivo es el del archivo original, guardado en la carpeta raíz. Así puedes aprovechar las fotos que has subido de la forma más sencilla, sin depender de esta aplicación.
Esquema de la estructura de carpetas:
```bash
├── 2022
│   ├── 07
│   │   ├── 02
│   │   │   ├── 20220702_100940.JPG
│   │   │   ├── 20220702_111416.JPG
│   │   │   └── 20220702_111508.JPG
│   │   └── 03
│   │       ├── 20220703_101923.DNG
│   │       ├── 20220703_112336.DNG
│   │       └── 20220703_112338.DNG
├── 2023
│   └── 01
│       └── 03
│           ├── 20230103_112348.JPG
│           ├── 20230103_124634.JPG
│           └── 20230103_124918.DNG
└── .thumbnail
     └── 2022
         └── 07
             ├── 02
             │   ├── 20220702_100940.JPG
             │   ├── 20220702_111416.JPG
             │   └── 20220702_111508.JPG
             └── 03
                 ├── 20220703_101923.DNG
                 ├── 20220703_112336.DNG
                 └── 20220703_112338.DNG
```


### Historial de estrellas

[![Star History Chart](https://api.star-history.com/svg?repos=fregie/pho&type=Date)](https://star-history.com/#fregie/pho&Date)
