# game_score

## Release

Desde la raíz del proyecto:

```bash
node scripts/release.js
```

El asistente solicita versión, número de compilación y mensaje del commit.
Permite generar el AAB de Android, el IPA de iOS, ambos o solo hacer el commit.
Incluye todos los cambios de Git con `git add -A`.

Los archivos y símbolos se guardan en `release_builds/<versión>+<compilación>/`.
Para Android se necesita `android/key.properties`; para iOS, macOS y Xcode.
La subida del IPA usa `upload-app` si se confirma. El envío del commit y del
tag a `origin` también es opcional. El AAB se sube manualmente a Google Play.

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
