# Multiscreen Preview SDK

<details open>
<summary><img src="flag-us.svg" width="20" height="15" alt=""> <strong>English</strong></summary>

[Changelog](changelog.md)

Run your Flutter app on an Android phone and see the same session in a browser at phone, tablet, foldable and desktop window sizes.

**Multiscreen Preview is currently free.** No account, payment or manual activation key is required. Your preview runs locally.

## Installation

Use Windows x64, Flutter 3.47 or newer with Dart 3.13+, the Android SDK, Git and VS Code. Make sure `flutter`, `dart`, `git` and `code` are available in your terminal.

Open **PowerShell 7 or later** in the folder containing your Flutter app’s `pubspec.yaml` and run this line to add the package and configure VS Code.

```powershell
flutter pub add --dev multiscreen_preview --git-url=https://github.com/jianLicio/multiscreen-preview-sdk.git --git-ref=stable && dart run multiscreen_preview:setup
```

If you import the package from `lib/`, omit `--dev` to add it to `dependencies`. In Windows PowerShell 5.1, run the commands on either side of `&&` separately. Run the second only if the first succeeds.

Setup downloads the matching [Windows runtime](https://github.com/jianLicio/multiscreen-preview-sdk/releases), checks its SHA-256 digest, installs the VS Code extension and configures **Run and Debug**. The runtime includes Node.js.

1. Reload VS Code and connect a physical Android phone with USB debugging enabled.
2. Accept the USB debugging prompt on the phone.
3. Choose the **Multiscreen Preview** configuration for your app and press **F5**.

To choose a browser, set `browser: firefox` in the top-level `multiscreen_preview` section of your app's `pubspec.yaml` and rerun setup. The choices are `firefox`, `chrome`, `edge` and `brave`. If the requested browser is unavailable, the terminal warns you and the system browser opens.

**Ctrl+click** to select devices. Drag the dotted handle at the top right to move the group to another panel or outside all panels to open a separate window. Drag inside a preview to scroll its content. The project remembers the groups, settings and window positions in `.local-operations/session-panel.json`.

The insertion bar and dashed outline show where a device will land. Press **Esc** to cancel the move. After removing a device, you have seven seconds to undo it.

**Settings → Panel color** follows the active app theme by default. Pick a color to save it for this project or select **Use app color** to follow the phone again. To override both options, set `primary_color: "#FFD630"` in the top-level `multiscreen_preview` section of the app's `pubspec.yaml` and restart the preview.

### Updates

The lockfile records a specific Git commit. To update to the latest verified release on `stable`, run the following commands and review the lockfile changes.

```powershell
flutter pub upgrade multiscreen_preview
dart run multiscreen_preview:setup
```

### Offline use

Connect to the internet for installation and the first session. The preview checks a signed authorization on GitHub at startup and once a day during use. You can work offline until the current authorization expires, up to 30 days from issuance. Reconnect to renew. If the publisher ends access, connected installations stop at the next successful check and offline installations stop at expiry.

## Show controls only on the controller

To keep a debug menu visible on the controlling device and out of browser previews, wrap just the menu in `Offstage`. If you import the package from `lib/`, declare `multiscreen_preview` under `dependencies` in `pubspec.yaml`.

```dart
import 'package:flutter/widgets.dart';
import 'package:multiscreen_preview/multiscreen_preview.dart';

Widget controllerOnly(BuildContext context, Widget menu) {
  return Offstage(
    offstage: PanelViewport.maybeOf(context)?.size != null,
    child: menu,
  );
}
```

Call `controllerOnly(context, menu)` in `build` below `PanelSurface`. The viewport has a size only while rendering a simulated screen. On the controller, `size` is null. Outside a preview session, `maybeOf` can return null, so the menu stays visible. Keep any debug-only or release checks in place. `Offstage` keeps the menu mounted and preserves its state.

## Remove from a project

From the Flutter app root, stop the preview and run `dart run multiscreen_preview:remove --dry-run` to review the changes. To apply them, run

```sh
dart run multiscreen_preview:remove
```

The command lists the files and asks for confirmation. Press Enter to cancel. It removes the generated files, local panel settings, preview launch profiles, dedicated tasks, setup commands and package entries in `pubspec.yaml` and `pubspec_overrides.yaml`. It then refreshes `pubspec.lock` with `flutter pub get --offline`. Unrelated settings and the shared VS Code extension and runtime stay in place.

If the app still imports the package or generated files have been customized, the command lists the conflicts and stops before editing. It detects the editor or system language and defaults to English. Use `--locale=en`, `--locale=pt`, `--locale=es` or `--locale=zh` to choose the language.

</details>

<details>
<summary><img src="flag-br.png" width="20" height="15" alt=""> <strong>Português</strong></summary>

[Histórico de alterações](changelog.md)

**O Multiscreen Preview é gratuito por enquanto.** Rode seu app Flutter em um celular Android e acompanhe a mesma sessão no navegador em tamanhos de telefone, tablet, dobrável e janela.

No Windows x64, instale Flutter 3.47 ou superior com Dart 3.13+, Android SDK, Git e VS Code. Verifique se o terminal reconhece o comando `code`.

Abra o **PowerShell 7 ou superior** na pasta que contém o `pubspec.yaml` do app Flutter. Execute esta linha para adicionar o pacote e configurar o VS Code.

```powershell
flutter pub add --dev multiscreen_preview --git-url=https://github.com/jianLicio/multiscreen-preview-sdk.git --git-ref=stable && dart run multiscreen_preview:setup
```

Se o app importar o pacote em `lib/`, remova `--dev` para adicioná-lo a `dependencies`. No Windows PowerShell 5.1, execute separadamente os comandos antes e depois de `&&`. Só execute o segundo se o primeiro terminar com sucesso.

Recarregue o VS Code, conecte um celular Android físico e autorize a depuração USB. Em **Executar e Depurar**, selecione **Multiscreen Preview** e pressione **F5**.

Para escolher o navegador, adicione `navegador: firefox` à seção `multiscreen_preview` na raiz do `pubspec.yaml` e repita o setup. Se o navegador estiver indisponível, o terminal avisa e o painel abre no navegador padrão. Use **Ctrl+clique** para selecionar vários dispositivos. Arraste os pontos no canto superior direito para mover o grupo entre painéis ou para uma nova janela. Arraste dentro da prévia para rolar o conteúdo. O projeto guarda os grupos, as preferências e as posições em `.local-operations/session-panel.json`.

A barra e o contorno tracejado indicam onde o dispositivo vai ficar. Pressione **Esc** para cancelar o movimento. Ao remover um dispositivo, você tem sete segundos para desfazer a remoção.

Em **Configurações → Cor do painel**, escolha uma cor para o projeto ou marque **Usar cor do aplicativo** para acompanhar o tema do celular. Para fixar a cor, adicione `primary_color: "#FFD630"` à seção `multiscreen_preview` na raiz do `pubspec.yaml` do app e reinicie a prévia. Essa opção tem prioridade sobre as demais.

O painel roda localmente. A instalação e a primeira sessão exigem internet. O preview consulta a autorização assinada no GitHub ao abrir e uma vez por dia durante o uso. Você pode trabalhar offline até o vencimento, no máximo 30 dias após a emissão. Se a oferta terminar, o acesso se encerra na próxima consulta bem-sucedida ou no vencimento da autorização offline.

Para atualizar a versão fixada no `pubspec.lock`, execute `flutter pub upgrade multiscreen_preview` e repita o setup.

### Mostrar controles apenas no dispositivo controlador

Para manter um menu de depuração no dispositivo controlador e ocultá-lo nas prévias do navegador, envolva apenas o menu com `Offstage`. Se importar o pacote em `lib/`, declare `multiscreen_preview` em `dependencies` no `pubspec.yaml`.

```dart
import 'package:flutter/widgets.dart';
import 'package:multiscreen_preview/multiscreen_preview.dart';

Widget controllerOnly(BuildContext context, Widget menu) {
  return Offstage(
    offstage: PanelViewport.maybeOf(context)?.size != null,
    child: menu,
  );
}
```

Use `controllerOnly(context, menu)` no método `build` de um widget abaixo de `PanelSurface`. O campo `size` só tem valor durante a renderização de uma tela simulada. No controlador, `size` é nulo. Fora de uma sessão, `maybeOf` pode retornar `null` e o menu continua visível. Mantenha as verificações que restringem o menu ao modo de depuração. O `Offstage` mantém o menu montado e preserva seu estado.

### Remover do projeto

Encerre a prévia e rode `dart run multiscreen_preview:remove --dry-run` na raiz do app para conferir a lista. Para remover, execute `dart run multiscreen_preview:remove` e confirme. Enter cancela. Use `--locale=pt` se quiser escolher português.

O comando remove arquivos gerados, preferências locais do painel, configurações de execução, tarefas e comandos de preparação da prévia. Também retira o pacote do `pubspec.yaml` e do `pubspec_overrides.yaml` e atualiza o `pubspec.lock` com `flutter pub get --offline`. Se houver integrações manuais pendentes, ele lista os arquivos e para antes de editar. A extensão do VS Code e o motor continuam disponíveis para outros projetos.

</details>

<details>
<summary><img src="flag-es.png" width="20" height="15" alt=""> <strong>Español</strong></summary>

[Registro de cambios](changelog.md)

**Multiscreen Preview es gratuito por ahora.** En Windows x64, instala Flutter 3.47 o posterior con Dart 3.13+, Android SDK, Git y VS Code.

Abre **PowerShell 7 o posterior** en la carpeta que contiene el `pubspec.yaml` de tu app Flutter y ejecuta esta línea.

```powershell
flutter pub add --dev multiscreen_preview --git-url=https://github.com/jianLicio/multiscreen-preview-sdk.git --git-ref=stable && dart run multiscreen_preview:setup
```

Si importas el paquete desde `lib/`, omite `--dev`.

Vuelve a cargar VS Code, conecta un teléfono Android físico, autoriza la depuración USB, selecciona **Multiscreen Preview** y pulsa **F5**.

La sesión se ejecuta en tu equipo. La instalación y el primer uso requieren conexión. Se comprueba la autorización firmada al iniciar y una vez al día durante el uso. Puedes trabajar sin conexión hasta su vencimiento, como máximo 30 días desde la emisión. Si se retira el servicio, el acceso termina en la siguiente comprobación correcta o al vencer la autorización sin conexión.

Para elegir el navegador, añade `navegador: firefox` a la sección `multiscreen_preview` en la raíz del `pubspec.yaml` y repite la configuración. Si el navegador no está disponible, el terminal avisa y se abre el navegador predeterminado. Usa **Ctrl+clic** para seleccionar varios dispositivos. Arrastra el icono de puntos de la esquina superior derecha para mover el grupo entre paneles o a una ventana nueva. Arrastra dentro de la vista previa para desplazar el contenido. El proyecto guarda los grupos, preferencias y posiciones en `.local-operations/session-panel.json`.

La barra de inserción y el contorno discontinuo indican dónde quedará el dispositivo. Pulsa **Esc** para cancelar el movimiento. Si eliminas un dispositivo, tienes siete segundos para deshacer la acción.

En **Configuración → Color del panel**, elige un color para el proyecto o selecciona **Usar el color de la aplicación** para seguir el tema del teléfono. Para fijar el color, añade `primary_color: "#FFD630"` a la sección `multiscreen_preview` en la raíz del `pubspec.yaml` de la app y reinicia la vista previa. Esta opción tiene prioridad sobre las demás.

### Mostrar controles solo en el dispositivo controlador

Para mantener un menú de depuración en el dispositivo controlador y ocultarlo en las vistas previas del navegador, envuelve solo el menú con `Offstage`. Si importas el paquete desde `lib/`, declara `multiscreen_preview` en `dependencies` en el archivo `pubspec.yaml`.

```dart
import 'package:flutter/widgets.dart';
import 'package:multiscreen_preview/multiscreen_preview.dart';

Widget controllerOnly(BuildContext context, Widget menu) {
  return Offstage(
    offstage: PanelViewport.maybeOf(context)?.size != null,
    child: menu,
  );
}
```

Usa `controllerOnly(context, menu)` en el método `build` de un widget bajo `PanelSurface`. El campo `size` solo tiene valor al renderizar una pantalla simulada. En el controlador, `size` es nulo. Fuera de una sesión, `maybeOf` puede devolver `null` y el menú sigue visible. Conserva las comprobaciones que limitan el menú al modo de depuración. `Offstage` mantiene el menú montado y conserva su estado.

### Eliminar del proyecto

Cierra la vista previa y ejecuta `dart run multiscreen_preview:remove --dry-run` en la raíz de la app para revisar los archivos. Ejecuta `dart run multiscreen_preview:remove` y confirma para eliminar la integración. Pulsa Intro para cancelar. Puedes elegir el idioma con `--locale=es`.

El comando elimina los archivos generados, las preferencias locales del panel, las configuraciones de inicio, las tareas y los comandos de preparación de la vista previa. Quita el paquete de `pubspec.yaml` y `pubspec_overrides.yaml` y actualiza `pubspec.lock` con `flutter pub get --offline`. Si encuentra integraciones manuales pendientes, muestra los archivos y se detiene antes de editar. La extensión de VS Code y el motor siguen disponibles para otros proyectos.

</details>

<details>
<summary><img src="flag-cn.png" width="20" height="15" alt=""> <strong>简体中文</strong></summary>

[更新日志](changelog.md)

**Multiscreen Preview 目前免费使用。** 请在 Windows x64 上安装 Flutter 3.47 或更高版本、Dart 3.13 或更高版本、Android SDK、Git 和 VS Code。

在 Flutter 应用的 `pubspec.yaml` 所在目录打开 **PowerShell 7 或更高版本**，运行以下命令。

```powershell
flutter pub add --dev multiscreen_preview --git-url=https://github.com/jianLicio/multiscreen-preview-sdk.git --git-ref=stable && dart run multiscreen_preview:setup
```

如果在 `lib/` 中导入此包，请去掉 `--dev`。

重新加载 VS Code，连接 Android 真机并授权 USB 调试，选择 **Multiscreen Preview** 配置后按 **F5**。

预览在本机运行。安装和首次使用需要联网。启动时和使用期间每天都会检查签名授权。离线使用期限为授权签发后最多 30 天。如果发布者停止提供服务，联网用户将在下次成功检查时停止使用，离线用户将在授权到期时停止使用。

要选择浏览器，请在 `pubspec.yaml` 的顶层 `multiscreen_preview` 配置中添加 `browser: firefox` 并重新运行安装命令。找不到指定浏览器时，终端会提示并打开系统默认浏览器。按住 **Ctrl** 单击可选择多台设备。拖动右上角的点阵手柄可将整组设备移到其他面板或新窗口。在预览内拖动可滚动内容。项目会将设备分组、偏好和窗口位置保存在 `.local-operations/session-panel.json`。

插入标记和虚线框会显示设备松开后的位置。按 **Esc** 可取消移动。移除设备后，可在七秒内撤销操作。

在 **Settings → Panel color** 中可选择项目颜色，也可勾选 **Use app color** 跟随手机上应用的主题。若要固定颜色，请在应用的 `pubspec.yaml` 顶层 `multiscreen_preview` 配置中添加 `primary_color: "#FFD630"`，然后重新启动预览。此设置优先于面板和应用的颜色。

### 仅在控制设备上显示控件

如需在控制设备上保留调试菜单，同时在浏览器预览中隐藏它，请仅用 `Offstage` 包裹菜单。如果在 `lib/` 中导入此包，请将 `multiscreen_preview` 添加到 `pubspec.yaml` 的 `dependencies` 中。

```dart
import 'package:flutter/widgets.dart';
import 'package:multiscreen_preview/multiscreen_preview.dart';

Widget controllerOnly(BuildContext context, Widget menu) {
  return Offstage(
    offstage: PanelViewport.maybeOf(context)?.size != null,
    child: menu,
  );
}
```

在 `PanelSurface` 下方组件的 `build` 方法中调用 `controllerOnly(context, menu)`。只有渲染模拟屏幕时，`size` 才有值。在控制设备上，`size` 为 `null`。在预览会话之外，`maybeOf` 可能返回 `null`，此时菜单仍会显示。请保留用于限制菜单仅在调试模式下显示的检查。`Offstage` 会保持菜单挂载并保留其状态。

### 从项目中移除

关闭预览后，在应用根目录运行 `dart run multiscreen_preview:remove --dry-run` 查看文件列表。运行 `dart run multiscreen_preview:remove` 并确认即可移除。直接按回车键可取消。可用 `--locale=zh` 指定简体中文。

命令会移除生成的文件、面板的本地设置、预览启动配置、任务和安装命令，清理 `pubspec.yaml` 和 `pubspec_overrides.yaml`，然后用 `flutter pub get --offline` 更新 `pubspec.lock`。如有尚未处理的自定义集成，命令会列出相关文件并停止，不会修改项目。其他项目仍可使用共享的 VS Code 扩展和运行环境。

</details>
