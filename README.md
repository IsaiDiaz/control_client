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
