# control_client

Cliente Flutter de Controlv2. La aplicación carga la URL del backend desde la variable `API_BASE_URL` de un archivo local `.env`.

## Requisitos

- Flutter instalado y disponible en el `PATH`.
- Dart SDK compatible con `^3.13.7`, según [`pubspec.yaml`](pubspec.yaml).
- Un dispositivo Android accesible o un entorno de escritorio Windows. El código también reconoce macOS para desarrollo.
- El backend ejecutándose y accesible desde el dispositivo o equipo donde se inicia la aplicación.

## Configurar la URL local

En este directorio, crea un archivo local llamado `.env` con esta única configuración inicial:

```dotenv
API_BASE_URL=http://<IP_LOCAL>:8090
```

Reemplaza `<IP_LOCAL>` por una dirección IP accesible desde el dispositivo Android o desde el equipo de escritorio. El valor se pasa directamente a PocketBase; debe incluir el esquema (`http://`) y el puerto `8090`.

No uses `localhost` desde Android: allí `localhost` apunta al propio dispositivo, no al equipo que ejecuta el backend. Frontend y backend deben estar en una red con conectividad entre ambos y el firewall debe permitir el puerto `8090`.

`.env` está incluido en [`.gitignore`](.gitignore) y no debe versionarse. No pongas secretos en él; esta variable solo identifica la URL local del backend.

## Instalar dependencias

Desde este directorio:

```sh
flutter pub get
```

## Ejecutar

Con el archivo `.env` creado y el backend iniciado:

### Windows

```sh
flutter run -d windows
```

### Android

Con un dispositivo o emulador Android disponible:

```sh
flutter run -d android
```

El proyecto contiene las plataformas Windows y Android y el código distingue ambas plataformas. La aplicación web no está soportada por la detección de plataforma actual.

## Pruebas y análisis

El proyecto contiene pruebas en `test/` y configuración de lint en [`analysis_options.yaml`](analysis_options.yaml):

```sh
flutter test
flutter analyze
```

Estas instrucciones describen comandos disponibles; no se afirma que hayan sido ejecutados en esta actualización.

## Problemas frecuentes de conexión

- Comprueba que el backend escucha en `0.0.0.0:8090` y que `http://<IP_LOCAL>:8090/api/health` responde desde el equipo de desarrollo.
- Desde Android, sustituye `<IP_LOCAL>` por la IP de la máquina donde corre el backend; no uses `localhost`.
- Confirma que ambos dispositivos están en una red accesible y que el firewall no bloquea el puerto `8090`.
- Si falta `API_BASE_URL`, la aplicación no puede iniciar su cliente PocketBase.

## CI y prereleases de develop

Los PR hacia `develop` ejecutan análisis y pruebas sin acceso al environment. Los push a `develop` intentan compilar Android y Windows y publicar una prerelease; las ejecuciones se agrupan y **no se garantiza una prerelease por cada push exitoso**. No se publica desde `main`. En GitHub configura el environment `develop_environments` y su variable no vacía `API_BASE_URL`. La URL se incluye públicamente en ambos ejecutables: nunca incluyas secretos. Si el environment requiere aprobación, las compilaciones esperan esa aprobación.

### Acceso exclusivo para pruebas

1. En el repositorio, abre **Settings → Environments → develop_environments → Environment variables**. Configura `API_BASE_URL` con la URL pública de una API **exclusivamente de pruebas**. No uses credenciales ni apuntes a producción: el cliente no puede comprobar qué datos sirve esa URL.
2. En **Add environment variable**, crea `APP_ENV` con el valor exacto `pruebas` (minúsculas, sin espacios). No definas `APP_ENV` a nivel de organización ni de repositorio: GitHub puede heredar esas variables si falta la del environment.
3. El próximo push a `develop` usará estas variables para el APK y Windows. Para volver a producción, establece `APP_ENV=produccion` y recompila. La aplicación no consulta GitHub; cambiar variables no actualiza artefactos anteriores.

Solo se muestra **PRUEBAS** cuando el modo compilado es `pruebas` y la URL de `.env` coincide exactamente con la URL no vacía fijada al compilar. Cualquier otro valor, la ausencia de configuración de pruebas o una URL distinta conserva las restricciones de producción, incluso en debug. Editar `.env` no convierte una compilación de producción en una de pruebas.

En pruebas, Windows, Android, Linux y macOS admiten los roles conocidos de ambas plataformas sin comprobar el PC anfitrión. No cambian la autenticación, los permisos, la autoridad del administrador, el proyecto, el rol efectivo ni los controles del servidor.

Para compilar localmente, usa la misma URL de pruebas en `.env` y en el siguiente comando (Base64 URL-safe de los bytes UTF-8, con relleno, no es cifrado):

```sh
python -c "import base64; print(base64.urlsafe_b64encode('http://qa.test:8090'.encode()).decode())"
```

Sustituye la URL de ejemplo y reemplaza el valor de `TEST_API_BASE64` por el resultado en cada comando. Ejecuta el de Windows desde Windows:

```sh
flutter build apk --release --dart-define=APP_ENV=pruebas --dart-define=TEST_API_BASE64=aHR0cDovL3FhLnRlc3Q6ODA5MA==
flutter build windows --release --dart-define=APP_ENV=pruebas --dart-define=TEST_API_BASE64=aHR0cDovL3FhLnRlc3Q6ODA5MA==
```

Para producción omite ambos `--dart-define`. HTTP local sigue admitido.

### Versionado y distribución

Las etiquetas son `develop-vX.Y.Z`: la primera es `0.0.1`, después cambios breaking incrementan major, `feat` minor y los demás patch. El número de build es el número de commits alcanzables y ambos artefactos comparten versión. GitHub Actions puede reemplazar ejecuciones pendientes y una ejecución cuyo SHA ya no es la punta de `develop` se detiene: los commits pueden agruparse en la siguiente prerelease, en lugar de publicar una por cada push. Un conflicto de etiqueta/release también se detiene sin sobrescribir; revisa y resuelve manualmente cualquier release incompleta.

El APK release usa la firma debug predeterminada de Gradle, generada en cada runner: es solo para pruebas, no para distribución estable ni actualizaciones confiables entre builds. El ZIP de Windows contiene todo el directorio release y debe extraerse completo. Flutter está fijado a 3.47.9.

La generación de `.env` escapa comillas simples y convierte saltos de línea en texto literal para impedir que creen variables adicionales. Por limitaciones del parser `flutter_dotenv`, valores con saltos de línea o que terminan en barra invertida no conservan necesariamente su valor original.
