# XAMPP セキュリティ更新（非公式）

XAMPP for Windows の Apache、PHP、MariaDB などを、脆弱性を修正した新しいものに入れ替えるための更新スクリプトとインストーラーです。XAMPP 8.6.x、8.5.x、8.2.x に対応しています（インストーラーは、公式の XAMPP 8.6.0、8.5.13、8.2.12 をもとにしています）。PHP、Apache Lounge、MariaDB などで修正版が出ると、GitHub Actions が自動で新しいリリースを作って公開します（[自動リリース](#自動リリース)）。

> [!IMPORTANT]
> Apache Friends（XAMPP の開発元）による公式の配布物ではありません。XAMPP の公式版が更新されるまでのつなぎとしてお使いください。

## 入れ替える部品

### XAMPP 8.6.0

<!-- auto:components 8.6.0 -->
| 部品 | XAMPP 8.6.0 | 更新後 | 主な理由 |
| --- | --- | --- | --- |
| PHP | 8.6.0 | 8.6.1 | 2026 年 12 月の 15 件の脆弱性（PHP の Apache モジュールの CVE-2026-151113 / CVE-2026-150630、CVE-2026-128988 など。critical 5 件を含む） |
| PEAR の Archive_Tar | 1.4.0 | 1.6.1 | CVE-2020-36193（実際の攻撃が確認されている）などの脆弱性。1.6.0 までは PHP 8.6 で非推奨の警告が出る |
| CA バンドル（PHP が証明書の検証に使う） | 2026-11-05 版 | 2026-12-03 版 | curl.se の最新版 |
| Apache | 2.4.72（OpenSSL 3.5.10） | 入れ替えない | 最新版 |
| MariaDB | 10.11.20 | 入れ替えない | 最新版 |
| phpMyAdmin | 5.2.3 | 入れ替えない | 最新版 |
<!-- /auto:components -->

### XAMPP 8.5.13

<!-- auto:components 8.5.13 -->
| 部品 | XAMPP 8.5.13 | 更新後 | 主な理由 |
| --- | --- | --- | --- |
| Apache | 2.4.71（OpenSSL 3.5.9） | 2.4.72（OpenSSL 3.5.10） | 2.4.72 で修正された 14 件の脆弱性（critical 1 件を含む） |
| MariaDB | 10.11.19 | 10.11.20 | 10.11.20 で修正された 13 件の脆弱性（CVSS は最大 7.5） |
| PEAR の Archive_Tar | 1.4.0 | 1.6.1 | CVE-2020-36193（実際の攻撃が確認されている）などの脆弱性。1.4.0 は PHP 8.5 では読み込むと Fatal error になり、使えない |
| CA バンドル（PHP が証明書の検証に使う） | 2026-11-05 版 | 2026-12-03 版 | curl.se の最新版 |
| PHP | 8.5.13 | 8.5.14 | <!--auto-->[8.5.14 までの修正](https://www.php.net/ChangeLog-8.php#8.5.14)<!--/auto--> |
| phpMyAdmin | 5.2.3 | 入れ替えない | 最新版 |
<!-- /auto:components -->

### XAMPP 8.2.12

<!-- auto:components 8.2.12 -->
| 部品 | XAMPP 8.2.12 | 更新後 | 主な理由 |
| --- | --- | --- | --- |
| PHP | 8.2.12 | 8.2.37 | PHP2Shell（CVE-2026-109618 / CVE-2026-109619）と、2026 年 11 月の 13 件（CVE-2026-129496 など）<!--auto-->（最新: [8.2.37 までの修正](https://www.php.net/ChangeLog-8.php#8.2.37)）<!--/auto--> |
| Apache | 2.4.58（OpenSSL 3.1.3） | 2.4.72（OpenSSL 3.5.10） | 2.4.59〜2.4.72 で修正された多数の脆弱性、OpenSSL 3.1 のサポート終了 |
| MariaDB | 10.4.32 | 11.4.14 | 10.4 のサポート終了（2024 年 6 月）。11.4 は長期サポート版（2029 年 5 月まで） |
| phpMyAdmin | 5.2.1 | 5.2.3 | 5.2.2 で修正された XSS などの脆弱性（PMASA-2025-1〜3） |
| PEAR の Archive_Tar | 1.4.0 | 1.6.1 | CVE-2020-36193（実際の攻撃が確認されている）などの脆弱性 |
| CA バンドル（PHP が証明書の検証に使う） | 2022-04-26 版 | 2026-12-03 版 | その後に信頼されなくなったルート証明書が残り、新しいルート証明書がない |
<!-- /auto:components -->

「更新後」の版は、上流で修正版が出ると自動で新しくなります。自動で新しくした部品の修正内容は、各リリースのリリースノートと、「主な理由」のリンクを見てください。

Apache Friends は、公式の XAMPP を作り直しています（インストーラーのファイル名の末尾が `-2` のもの）。作り直した 8.5.13 は Apache 2.4.72（OpenSSL 3.5.10）と MariaDB 10.11.20 になっていますが、PHP は 8.5.13 のままです。この作り直し版も、更新スクリプトとインストーラーで更新できます（すでに新しい部品はそのままにして、PHP などを入れ替えます）。上の表の「XAMPP 8.5.13」の列は、最初に出た版（ファイル名の末尾が `-0`）のものです。

公式の XAMPP には、もとにしている版より新しいもの（2026 年 12 月の時点で 8.6.1、8.5.14、8.2.37）もあります。これらも、同じ系列のインストーラーと更新スクリプトの対象です。すでに新しい部品はそのままにして、古い部品だけを入れ替えます。動作を確かめているのは、XAMPP 8.6.0、8.5.13、8.2.12 からの更新です。

## 背景

このリポジトリを作ったとき（2026 年 12 月）の経緯です。

### Apache 2.4.72

- 2026 年 12 月 9 日に Apache HTTP Server 2.4.72 が公開され、14 件の脆弱性（critical 1 件、important 4 件、moderate 4 件、low 5 件）が修正されました。
  - critical の CVE-2026-137827 は、mod_http2 でリモートからコードを実行される脆弱性です（2.4.17〜2.4.71。HTTP/2 を有効にし、`Require host` を使うか `HostnameLookups On` の場合）。XAMPP の初期設定では mod_http2 を読み込みません。
  - important は、mod_ssl（CVE-2026-121991、CVE-2026-130807）と mod_http2（CVE-2026-138782、CVE-2026-141404）の 4 件です。
- 公式の XAMPP 8.5.13（2026 年 11 月 20 日）の Apache 2.4.71 は、これらの影響を受けます。XAMPP 8.2.12 の Apache 2.4.58（2023 年 10 月）は、さらに多くの脆弱性の影響を受けます（Windows 版だけに関係する NTLM ハッシュの漏えい（CVE-2024-38472 など）や、実際の攻撃が確認されている mod_rewrite の脆弱性（CVE-2024-38475）を含みます）。
- Apache Lounge の 2.4.72 に同梱の OpenSSL は、長期サポート版（2030 年 4 月までサポート）の 3.5 系の最新版 3.5.10 です（XAMPP 8.5.13 の Apache は 3.5.9）。XAMPP 8.2.12 の OpenSSL 3.1.3 は、2025 年 3 月にサポートが終わっています。Apache の中で動く PHP の openssl 拡張と curl 拡張も、この OpenSSL を使います。

### PHP

- 2026 年 10 月 21 日、PHP 本体の重大な脆弱性 2 件（PHP2Shell）が公表され、修正版の PHP 8.2.35 / 8.3.36 / 8.4.27 / 8.5.12 が公開されました（CVSS v4 は 9.2）。
  - CVE-2026-109618（GHSA-w8hw-w9fx-j79w）: メモリ不足（OOM）時の中断処理で状態が壊れ、リモートでコードを実行される
  - CVE-2026-109619（GHSA-6wmf-4rv5-p3rp）: リクエストをまたいで残った古いグローバル状態を使ってしまい、リモートでコードを実行される
- 2026 年 11 月 19 日には、PHP 8.2.36 / 8.3.37 / 8.4.28 / 8.5.13 が公開され、タイムゾーンのキャッシュの use-after-free（CVE-2026-129496）やセッションファイルの扱い（CVE-2026-126714、CVE-2026-115560）など、リモートでコードを実行される脆弱性を含む 13 件（8.5 系はさらに 8.5 系だけの数件）が修正されました。PHP-CGI の脆弱性（CVE-2026-129538）は、XAMPP の初期設定で `/php-cgi/` に公開している `php-cgi.exe` に関係します。
- XAMPP 8.5.13 の PHP 8.5.13 は、これらの修正を含んでいます。XAMPP 8.2.12 の PHP 8.2.12 は、どちらの影響も受けます。

### MariaDB

- 2026 年 11 月 16 日に MariaDB 10.11.20 と 11.4.14 が公開され、13 件の脆弱性（CVE-2026-101679、CVE-2026-101796 など。CVSS は最大 7.5）が修正されました。XAMPP 8.5.13 の MariaDB 10.11.19 は、これらの影響を受けます。
- XAMPP 8.2.12 の MariaDB 10.4 は、2024 年 6 月にサポートが終わっています。長期サポート版の 11.4 に移行します。

### phpMyAdmin、PEAR の Archive_Tar、CA バンドル

- XAMPP 8.2.12 の phpMyAdmin 5.2.1 には、5.2.2 で修正された XSS などの脆弱性（PMASA-2025-1〜3）があります。
- XAMPP の PEAR（`php\pear`。PHP の include_path に入っています）の Archive_Tar 1.4.0 には、細工した tar の展開でファイルを書き換えられる脆弱性（CVE-2020-36193、CVE-2021-32610 など）があります。Archive_Tar で信頼できない tar を展開するアプリや、`pear install` を使う場合に影響します。
- XAMPP 8.5.13 の Archive_Tar も 1.4.0 のままで、PHP 8.5 では読み込んだ時点で Fatal error（Cannot use result of built-in function in write context）になり、使えません。1.6.0 にすると動きます。
- PEAR は終了し、pear.php.net は過去の配布物を残すだけになりました（`pear install` で新しい版は入りません）。Archive_Tar の開発は GitHub の [pear/Archive_Tar](https://github.com/pear/Archive_Tar) で続いています。PEAR の部品を使うアプリは、Composer（Packagist）への移行を検討してください。
- PHP の curl 拡張と openssl 拡張は、外部のサイトにつなぐときの証明書の検証に `apache\bin\curl-ca-bundle.crt` を使います（`php.ini` の `curl.cainfo` と `openssl.cafile`）。XAMPP 8.2.12 のものは 2022 年 4 月の版で、その後に Mozilla が信頼をやめた TrustCor、E-Tugra、Entrust などのルート証明書が残っています。XAMPP 8.5.13 のものは curl.se の 2026-11-05 版です。どちらも、curl.se の最新の 2026-12-03 版にします。

### Apache から curl 拡張を読み込めない問題（brotlidec.dll）

- PHP の curl 拡張は `brotlidec.dll` を使います。Apache の中で動く PHP は、`apache\bin` とシステムのフォルダから DLL を探すため、`php` フォルダにしかない DLL は見つかりません。XAMPP 8.2.12 で PHP を 8.2.35 以降にすると、この DLL が `apache\bin` になく、Apache から curl 拡張を読み込めなくなります。PHP の更新では、`apache\bin` に足りない DLL を追加します。
- XAMPP 8.5.13 は、`httpd-xampp.conf` の `LoadFile` で PHP の `brotlidec.dll` を Apache に先に読み込ませているため、この問題は起きません。Apache を 2.4.72 にしたあとも、Apache から curl 拡張を読み込めることを確かめています。

## どれを使うか

| 状況 | 使うもの |
| --- | --- |
| これから XAMPP を入れる | [インストーラー](#インストーラー)（XAMPP 8.5.13 版。PHP 8.6 が必要な場合は 8.6.0 版、PHP 8.2 が必要な場合は 8.2.12 版） |
| すでに XAMPP 8.6.x を使っている | XAMPP 8.6.0 版の[インストーラー](#既存の-xampp-をインストーラーで更新する)で、その XAMPP のフォルダを指定する（または[更新スクリプト](#既存の-xampp-を更新スクリプトで更新する)） |
| すでに XAMPP 8.5.x を使っている | XAMPP 8.5.13 版の[インストーラー](#既存の-xampp-をインストーラーで更新する)で、その XAMPP のフォルダを指定する（または[更新スクリプト](#既存の-xampp-を更新スクリプトで更新する)） |
| すでに XAMPP 8.2.x を使っている | XAMPP 8.2.12 版の[インストーラー](#既存の-xampp-をインストーラーで更新する)で、その XAMPP のフォルダを指定する（または[更新スクリプト](#既存の-xampp-を更新スクリプトで更新する)） |

- インストーラーでの更新と更新スクリプト（`update-xampp.bat`）は、同じ処理です。インストーラーは、更新に使う公式の配布物も同梱しているので、インターネットにつながっていなくても更新できます。
- XAMPP 8.6.x（<!--v:Php:8.6-->8.6.1<!--/v--> より前）では、PHP も <!--v:Php:8.6-->8.6.1<!--/v--> に入れ替えます。
- XAMPP 8.5.x（<!--v:Php:8.5-->8.5.14<!--/v--> より前）では、PHP も <!--v:Php:8.5-->8.5.14<!--/v--> に入れ替えます。
- XAMPP 8.3.x / 8.4.x は、更新スクリプトでだけ更新できます。PHP は入れ替えません（PHP が 2026 年 11 月の修正版の <!--v:PhpFixed:8.3-->8.3.37<!--/v--> / <!--v:PhpFixed:8.4-->8.4.28<!--/v--> 以降であることだけを確かめます）。Apache、MariaDB などの更新はできますが、動作は XAMPP 8.6.0、8.5.13、8.2.12 でだけ確かめています。
- XAMPP 8.0 / 8.1 系（PHP 8.0 / 8.1）は、PHP 本体のサポートが終わっていて修正版が出ないため対象外です。新しい XAMPP に移行するか、インストーラーで別のフォルダに入れ直してください。

## 既存の XAMPP を更新スクリプトで更新する

1. XAMPP コントロールパネルで Apache と MySQL を Stop します。サービスとして登録している場合は、サービスも停止します。
2. [Releases](../../releases) から `xampp-security-update-*.zip` をダウンロードして、好きな場所に展開します。
3. `update-xampp.bat` をダブルクリックします。PHP、Apache、MariaDB、phpMyAdmin の順に、必要なものを更新します（入っていない部品と、更新の必要がない部品は飛ばします）。それぞれ内容を確認して `y` を入力し、Enter キーを押します。`n` と答えた部品は飛ばして、次の部品に進みます。
4. 「完了しました」と表示されたら、XAMPP コントロールパネルで Apache と MySQL を Start します。
5. ブラウザーで `http://localhost/dashboard/phpinfo.php` を開き、Apache Version が Apache/<!--v:Apache-->2.4.72<!--/v--> になっていることを確認します。PHP Version と、`http://localhost/phpmyadmin/` に表示されるデータベースサーバーの版は、[入れ替える部品](#入れ替える部品)の「更新後」の版になります（XAMPP 8.5.x の MariaDB は <!--v:MariaDb:10.11-->10.11.20<!--/v-->、XAMPP 8.2.x は <!--v:MariaDb:11.4-->11.4.14<!--/v-->）。

一部の部品だけを更新するときは、`update-xampp-php.bat`、`update-xampp-apache.bat`、`update-xampp-mariadb.bat`、`update-xampp-phpmyadmin.bat` を使います。

XAMPP を `C:\xampp` 以外にインストールしている場合、各ドライブ直下の `\xampp` は自動で見つけます。それ以外の場所にある場合は、コマンドプロンプトでフォルダを指定してください。

```bat
update-xampp.bat -XamppDir D:\tools\xampp
```

インターネットにつながっていない PC では、別の PC で次のファイルのうち必要なものを入手し、`update-xampp.bat` と同じフォルダに置いてから実行してください。

| ファイル | 使う XAMPP | 入手先 |
| --- | --- | --- |
| <!--v:Apache:File-->`httpd-2.4.72-261209-Win64-VS18.zip`<!--/v--> | すべて | [Apache Lounge](https://www.apachelounge.com/download/) |
| <!--v:MariaDb:10.11:File-->`mariadb-10.11.20-winx64.zip`<!--/v--> | 8.6.x / 8.5.x（MariaDB 10.11） | [MariaDB](https://mariadb.org/download/) |
| <!--v:CaBundle:File-->`cacert-2026-12-03.pem`<!--/v--> | すべて | [curl.se](https://curl.se/docs/caextract.html) |
| <!--v:Php:8.6:File-->`php-8.6.1-Win32-vs18-x64.zip`<!--/v--> | 8.6.x（<!--v:Php:8.6-->8.6.1<!--/v--> より前） | [php.net](https://www.php.net/downloads.php?os=windows) |
| <!--v:Php:8.5:File-->`php-8.5.14-Win32-vs17-x64.zip`<!--/v--> | 8.5.x（<!--v:Php:8.5-->8.5.14<!--/v--> より前） | [php.net](https://www.php.net/downloads.php?os=windows) |
| <!--v:Php:8.2:File-->`php-8.2.37-Win32-vs16-x64.zip`<!--/v--> | 8.2.x | [php.net](https://www.php.net/downloads.php?os=windows) |
| <!--v:MariaDb:11.4:File-->`mariadb-11.4.14-winx64.zip`<!--/v--> | 8.2.x（MariaDB 10.4） | [MariaDB](https://mariadb.org/download/) |
| <!--v:PhpMyAdmin:File-->`phpMyAdmin-5.2.3-all-languages.zip`<!--/v--> | phpMyAdmin が <!--v:PhpMyAdmin-->5.2.3<!--/v--> より古いもの（8.2.x など） | [phpMyAdmin](https://www.phpmyadmin.net/downloads/) |
| <!--v:ArchiveTar:File-->`Archive_Tar-1.6.1.tar.gz`<!--/v--> | すべて | [GitHub](https://github.com/pear/Archive_Tar/releases)（タグのアーカイブ） |

以前の版のこのスクリプトで更新した場合や、公式の zip を手作業で上書きして部品を新しくしている場合も、このスクリプトを実行してください。足りない DLL の追加、Archive_Tar と CA バンドルの更新、弱い証明書の作り直しを含め、必要なものだけを行います。

### PHP の更新で行うこと（update-xampp-php.bat）

いまの PHP の系列によって、入れ替え先が変わります。

| いまの PHP | 行うこと |
| --- | --- |
| 8.2 系 | <!--v:Php:8.2-->8.2.37<!--/v--> に入れ替える |
| 8.5 系 | <!--v:Php:8.5-->8.5.14<!--/v--> より前なら <!--v:Php:8.5-->8.5.14<!--/v--> に入れ替える |
| 8.6 系 | <!--v:Php:8.6-->8.6.1<!--/v--> より前なら <!--v:Php:8.6-->8.6.1<!--/v--> に入れ替える |
| 8.3 / 8.4 系 | 入れ替えない。<!--v:PhpFixed:8.3-->8.3.37<!--/v--> / <!--v:PhpFixed:8.4-->8.4.28<!--/v--> より前なら、何もせずに止まる（公式の XAMPP の最新版に更新してください） |

1. php.net から公式の PHP（スレッドセーフ版、x64）を取得し、php.net が公開している SHA-256 と照合します。一致しないファイルは使いません。
2. XAMPP の `php` フォルダを `php_backup_<元のバージョン>_<日時>` にバックアップします。
3. 新しい PHP のファイルを `php` フォルダに上書きします。`php.ini`、PEAR など XAMPP 独自のファイルはそのまま残ります。
4. `apache\bin` の DLL をそろえます。XAMPP は、Apache から PHP の拡張を読み込めるよう、拡張が使う DLL の一部（ICU、libsasl、libssh2 など）を `apache\bin` にもコピーしています。これらを新しい PHP のものに更新し、`apache\bin` に足りない依存 DLL（curl 拡張が使う `brotlidec.dll` など）を追加します。これをしないと、Apache 上で curl 拡張などを読み込めません。
5. PEAR の Archive_Tar が古ければ <!--v:ArchiveTar-->1.6.1<!--/v--> にします（PEAR は終了したため、GitHub の pear/Archive_Tar のタグのアーカイブを取得して SHA-256 を照合し、`Archive\Tar.php` と PEAR の登録情報を書き換えます）。
6. CA バンドル（`apache\bin\curl-ca-bundle.crt`）が XAMPP に同梱の古いもの（または、このスクリプトの以前の版が入れたもの）なら、curl.se が Mozilla のデータから作っている <!--v:CaBundle-->2026-12-03<!--/v--> 版にします（curl.se が公開している SHA-256 と照合します）。自分で CA を足したものなど、変更されている場合は置き換えません。
7. `php.ini` に `session.upload_progress.enabled = Off` を追加します。PHP2Shell の公式のアドバイザリーは、アップロード進捗の機能を使っていないなら、修正版にしたあとも無効にしておくことを勧めています。使っている場合は `-NoHarden` を付けて実行してください（`update-xampp.bat -NoHarden` でもかまいません）。
8. `php.exe` と `httpd.exe -t` で、PHP と Apache が起動できることを確かめます。

PHP を入れ替えない場合（すでに新しい場合や、8.3 / 8.4 系の修正版の場合）は、4〜6 のうち必要なものだけを、`php` フォルダをバックアップしてから行います。Archive_Tar と CA バンドルを取得できなかった場合は、注意を表示してその 2 つだけを飛ばします（あとでもう一度実行すると更新します）。

### Apache の更新で行うこと（update-xampp-apache.bat）

Apache がすでに入れ替え先と同じ版の場合は、同梱の OpenSSL が入れ替え先より古いか、系列が違うとき（Apache Lounge が同じ版の Apache を新しい OpenSSL で作り直したときなど）だけ、次の手順で入れ替えます。そうでなければ、4 の証明書の確認だけを行います。入れ替え先より新しい版の Apache は入れ替えません。

1. Microsoft Visual C++ 再頒布可能パッケージ（x64）14.51 以上が入っていることを確かめます。入っていない場合は、[最新版](https://aka.ms/vc14/vc_redist.x64.exe) をインストールしてから実行してください（Apache Lounge は最新版を勧めています。この Apache が使う関数は、すべて 14.51 にあることを確かめています）。
2. Apache Lounge の Windows 版（<!--v:Apache:File-->`httpd-2.4.72-261209-Win64-VS18.zip`<!--/v-->）を取得し、Apache Lounge が公開している SHA-256 と照合します。Apache Lounge は最新版しか置かないため、取得できない場合は、このリポジトリのリリースに置いた同じ zip を使います。
3. 上書きするファイルを `apache_backup_<元のバージョン>_<日時>` に退避してから、`apache` フォルダの `bin`、`modules`、`include`、`lib` とライセンス文書を上書きします。設定（`conf`）はそのまま残ります。PHP と Apache の両方が使う DLL（`brotlidec.dll` など）も、Apache の新しいものになります。
4. HTTPS の証明書が弱い場合は、この PC だけの鍵で作り直します（localhost 用の自己署名証明書。RSA 2048 ビット、SHA-256）。XAMPP 8.2.12 付属の証明書は 1024 ビット鍵・SHA-1 署名で、OpenSSL 3.5 では読み込めず、そのままでは Apache が起動しません。作り直したくない場合は `-KeepCertificate` を付けます。XAMPP 8.5.13 付属の証明書（RSA 2048 ビット、SHA-256）は作り直しません。
5. `httpd.exe -v` と `httpd.exe -t` で起動できることを確かめ、PHP と有効な拡張が使う DLL が Apache から見つかることも確かめます。

### MariaDB の更新で行うこと（update-xampp-mariadb.bat）

いまの MariaDB の版によって、入れ替え先が変わります。

| いまの MariaDB | 入れ替え先 |
| --- | --- |
| 10.11 系（XAMPP 8.5.13 の 10.11.19 など） | <!--v:MariaDb:10.11-->10.11.20<!--/v-->（長期サポート版。2028 年 2 月までサポート） |
| 11.4 系 | <!--v:MariaDb:11.4-->11.4.14<!--/v-->（長期サポート版。2029 年 5 月までサポート） |
| サポートが終わった 10.4〜11.3（XAMPP 8.2.12 の 10.4.32 など。10.11 系を除く） | <!--v:MariaDb:11.4-->11.4.14<!--/v--> に移行する |

1. MariaDB 公式の Windows 版（`mariadb-<版>-winx64.zip`）を取得し、MariaDB が公開している SHA-256 と照合します。
2. `mysql` フォルダを、データを含めて丸ごと `mysql_backup_<元のバージョン>_<日時>` にバックアップします（ディスクの空きを先に確かめます）。
3. 元の MariaDB を一時的に起動して、正常に終了させます。XAMPP の MySQL の停止はプロセスの強制終了なので、そのままでは新しい版がデータを開けないためです。
4. `bin`、`lib`、`share` を新しい版に入れ替えます。`my.ini` はそのまま使います（新しい版が注意を出す省略形の `key_buffer` だけ、正式名の `key_buffer_size` に書き換えます）。
5. 新しい版を一時的に起動し、`mariadb-upgrade` でシステムテーブルなどを移行してから正常に終了させ、もう一度起動してエラーが出ないことを確かめます。
6. 途中で失敗した場合は、バックアップから元に戻します。

作業中に一時的に起動する MariaDB は、127.0.0.1 の空いているポートだけで待ち受け、権限の確認を省いた状態で動かします（root にパスワードを付けていても移行できます）。作業が終わるまで、XAMPP コントロールパネルで MySQL を操作しないでください。

`my.ini` で、データの置き場所（`datadir`、`innodb_data_home_dir`、`innodb_log_group_home_dir`）を `mysql\data` 以外にしている場合は、何も変更せずに止まります。このスクリプトは `mysql` フォルダの中だけをバックアップして移行するためです。

### phpMyAdmin の更新で行うこと（update-xampp-phpmyadmin.bat）

phpMyAdmin が <!--v:PhpMyAdmin-->5.2.3<!--/v--> より古い場合（XAMPP 8.2.12 の 5.2.1 など）に行います。

1. phpMyAdmin 公式の配布物（<!--v:PhpMyAdmin:File-->`phpMyAdmin-5.2.3-all-languages.zip`<!--/v-->）を取得し、phpMyAdmin が公開している SHA-256 と照合します。
2. いまの `phpMyAdmin` フォルダの名前を `phpMyAdmin_backup_<元のバージョン>_<日時>` に変えて残し、新しい phpMyAdmin を置いて `config.inc.php` を引き継ぎます。ほかに自分で追加したファイル（テーマなど）がある場合は、バックアップから写してください。

### 元に戻す

Apache と MySQL を止めてから、次のように実行します。更新とは逆の順（phpMyAdmin、MariaDB、Apache、PHP）に、各部品がいちばん新しいバックアップに戻ります（バックアップがない部品は飛ばします）。

```bat
update-xampp.bat -Restore
```

MariaDB を元に戻すと、更新したあとに追加・変更したデータは失われます（入れ替え後の `mysql` フォルダは `mysql_replaced_<日時>` という名前で残します）。PHP と phpMyAdmin も、入れ替え後のフォルダを `php_replaced_<日時>`、`phpMyAdmin_replaced_<日時>` という名前で残します。PHP を戻すと、Archive_Tar と CA バンドルも元に戻ります。

更新を何度か実行してバックアップが複数ある場合は、1 回の `-Restore` で新しいものから 1 つずつ戻ります。さらに古いバックアップが残っているときは、そのことを表示します。

部品ごとに戻すときは、`update-xampp-apache.bat -Restore` のように、各部品の bat に `-Restore` を付けて実行します。PHP と Apache の両方を戻すときは、Apache を先に戻してください。PHP のあとに Apache を更新した場合、PHP の更新で `apache\bin` に追加した DLL が Apache のバックアップに入るため、PHP を先に戻すと、その DLL が残ります。

### オプション

| オプション | 使えるスクリプト | 内容 |
| --- | --- | --- |
| `-XamppDir <フォルダ>` | すべて | XAMPP のフォルダを指定します。 |
| `-Restore` | すべて | いちばん新しいバックアップに戻します。 |
| `-Yes` | すべて | 確認の問い合わせを省略します。 |
| `-Force` | すべて | すでに更新後の版でも入れ替え直します。Apache や MySQL が動いている場合でも続行します（おすすめしません）。 |
| `-NoHarden` | PHP | `php.ini` を変更しません。 |
| `-PhpZip <ファイル>` | PHP | 手元にある公式の zip を使います（SHA-256 は照合します）。 |
| `-KeepCertificate` | Apache | 証明書が弱くても作り直しません。 |
| `-ApacheZip <ファイル>` | Apache | 手元にある Apache Lounge の zip を使います（SHA-256 は照合します）。 |
| `-MariaDbZip <ファイル>` | MariaDB | 手元にある MariaDB の zip を使います（SHA-256 は照合します）。 |
| `-PhpMyAdminZip <ファイル>` | phpMyAdmin | 手元にある phpMyAdmin の zip を使います（SHA-256 は照合します）。 |

`update-xampp.bat` に付けたオプションは、それを受け付ける部品のスクリプトにだけ渡します（たとえば `-NoHarden` は PHP だけ）。

## インストーラー

[Releases](../../releases) のインストーラーを実行します。インストール先に、XAMPP のないフォルダを指定すると新しく入れ、同じ系列の XAMPP があるフォルダを指定すると、その XAMPP を更新します。

| インストーラー | 中身 | 更新できる XAMPP |
| --- | --- | --- |
| <!--v:Setup:8.6.0-->`xampp-8.6.0-php8.6.1-apache2.4.72-mariadb10.11.20-setup.exe`<!--/v--> | 公式の XAMPP 8.6.0 をもとに、<!--v:Setup:8.6.0:Updated-->PHP<!--/v--> などを更新したもの（PHP 8.6 が必要な場合） | XAMPP 8.6.x（PHP 8.6 系） |
| <!--v:Setup:8.5.13-->`xampp-8.5.13-php8.5.14-apache2.4.72-mariadb10.11.20-setup.exe`<!--/v--> | 公式の XAMPP 8.5.13 をもとに、<!--v:Setup:8.5.13:Updated-->PHP、Apache、MariaDB<!--/v--> などを更新したもの（おすすめ） | XAMPP 8.5.x（PHP 8.5 系） |
| <!--v:Setup:8.2.12-->`xampp-8.2.12-php8.2.37-apache2.4.72-mariadb11.4.14-setup.exe`<!--/v--> | XAMPP 8.2.12 をもとに、<!--v:Setup:8.2.12:Updated-->PHP、Apache、MariaDB、phpMyAdmin<!--/v--> などを更新したもの（PHP 8.2 が必要な場合） | XAMPP 8.2.x（PHP 8.2 系） |

- 既定のインストール先は `C:\xampp` です。空白や日本語を含むフォルダは使えません。
- Microsoft Visual C++ 再頒布可能パッケージ（x64）14.51 以上が必要です。入っていない場合は、セットアップがダウンロードページを案内します。
- 既存の XAMPP の更新に使う公式の配布物（約 155 MB）を同梱しているため、インストーラーは約 250 MB あります。
- セットアップにはコード署名がないため、Windows の SmartScreen の警告が出ることがあります。その場合は、Releases に載せている SHA-256 と照合してから、「詳細情報」→「実行」を選んでください。

### 新しく入れる

| 部品 | 内容 |
| --- | --- |
| 必須 | Apache <!--v:Apache-->2.4.72<!--/v-->、PHP（<!--v:Php:8.6-->8.6.1<!--/v-->、<!--v:Php:8.5-->8.5.14<!--/v--> か <!--v:Php:8.2-->8.2.37<!--/v-->）、XAMPP コントロールパネル、ダッシュボードなど |
| 選択 | MariaDB（<!--v:MariaDb:10.11-->10.11.20<!--/v--> か <!--v:MariaDb:11.4-->11.4.14<!--/v-->）、phpMyAdmin <!--v:PhpMyAdmin-->5.2.3<!--/v--> |
| 入らない | Perl、Tomcat、FileZilla Server、Mercury Mail、Webalizer、fake sendmail（サポートが終わっているか古いため）、PHP の enchant 拡張 |

- 3 つのインストーラーは別の製品として登録されるので、別のフォルダに並べて入れることもできます。
- 管理者権限は必須ではありません。自分だけにインストールした場合は、インストール先を、インストールしたユーザー・SYSTEM・Administrators だけが変更できるようにします（`C:\` の直下に作ったフォルダは、既定では同じ PC のほかのユーザーも変更できるため）。すべてのユーザー向けにインストールした場合は、共用を前提に、継承したアクセス権のままにします。
- HTTPS 用の証明書は、インストールのときにこの PC だけの鍵で作ります。
- XAMPP の初期設定から次の点を変えています。元に戻すときは、`apache\conf\httpd.conf`、`apache\conf\extra\httpd-xampp.conf`、`mysql\bin\my.ini` の「xampp-security-update installer」と書いたコメントの箇所と、`php\php.ini` の `extension=zip` を編集してください。
  - `/php-cgi/` で `php-cgi.exe` を公開しない（PHP は Apache のモジュールとして動くため不要です）
  - `/cgi-bin/` と、ダッシュボードの `phpinfo.php` は、この PC からだけ使える
  - MariaDB は 127.0.0.1 だけで待ち受ける（ほかの PC からは接続できません）
  - PHP の zip 拡張を有効にする（ZipArchive を使うアプリのため。公式の XAMPP では無効）

### 既存の XAMPP をインストーラーで更新する

1. XAMPP コントロールパネルで Apache と MySQL を Stop します。サービスとして登録している場合は、サービスも停止します。
2. インストーラーを実行し、インストール先にその XAMPP のフォルダ（例: `C:\xampp`）を指定します。「この XAMPP を更新しますか？」と表示されたら「はい」を選びます。Apache や MySQL が動いていると、止めるように案内します。
3. 更新しているあいだは、更新スクリプトの画面が開きます（数分かかります。閉じないでください）。
4. 終わったら、XAMPP コントロールパネルで Apache と MySQL を Start します。

- 行うことは [更新スクリプト](#既存の-xampp-を更新スクリプトで更新する)（`update-xampp.bat`）と同じです。部品ごとにバックアップ（`php_backup_*` など）を取ってから入れ替え、MariaDB のデータは新しい版に移行します。すでに新しい部品はそのままにします。
- htdocs、設定（`php.ini`、`httpd.conf`、`my.ini` など）、データベースのデータは残します。設定を変えるのは更新スクリプトと同じもの（PHP を入れ替えるときに `php.ini` に `session.upload_progress.enabled = Off` を加えるなど）だけで、[新しく入れる](#新しく入れる)場合の初期設定の変更（zip 拡張を含む）は加えません。
- 更新の記録は、XAMPP のフォルダの `xampp-security-update\update-<日時>.log` に残ります。更新前に戻すときは、同じフォルダの `update-xampp.bat -Restore` を実行します。
- 更新できるのは同じ系列の XAMPP だけです（8.6.0 版は XAMPP 8.6.x、8.5.13 版は XAMPP 8.5.x、8.2.12 版は XAMPP 8.2.x）。ほかの XAMPP のフォルダを指定すると、何も変えずに止まります。
- 公式の XAMPP など、このインストーラー以外で入れた XAMPP を更新した場合は、このインストーラーのアンインストーラーを登録しません（その XAMPP は、元の方法でアンインストールしてください）。このインストーラーで入れた XAMPP を更新した場合は、登録を新しい版にします。
- サイレントインストール（`/VERYSILENT /SUPPRESSMSGBOXES /DIR=C:\xampp`）でも更新できます。更新に失敗した場合、セットアップは終了コード 10 で終わります。

## 注意

- PHP 8.2 系のサポートは 2026 年 12 月 31 日で終わります。それ以降は修正版が出ないため、XAMPP 8.5.13 版への移行を検討してください。
- XAMPP は開発用の環境です。MariaDB の root にはパスワードが設定されていません（XAMPP と同じ）。インターネットには公開しないでください。
- 既存の XAMPP の更新（インストーラー、更新スクリプト）では、その XAMPP の設定（`/php-cgi/` や `/cgi-bin/` の公開、MariaDB の待ち受けなど）を変えません。ほかの PC から接続できるネットワークで使う場合は、[新しく入れる](#新しく入れる)場合と同じ変更を検討してください。
- MariaDB 11.4 の `mysql.exe` でパスワードなしの root に接続すると、「--ssl-verify-server-cert is disabled」という警告が出ます。動作に問題はありません。
- PHP 2026 年 10 月以降の修正版では、`memory_limit` を大きく超えるメモリー確保（既定では 2 倍。`memory_limit` が 1GB を超える場合は +1GB）で、エラー処理を待たずにプロセスを終了する仕組みが加わりました。上限は新しい設定 `memory_hard_limit_percent` で変えられます。よく使う関数の大きな確保は通常の Fatal error で止まりますが、この上限に当たった場合、XAMPP（Apache + mod_php）では Apache の子プロセスごと終了し、そのとき処理中だった他のリクエストも切断されます。
- Apache の中で動く PHP の openssl 拡張と curl 拡張は、`apache\bin` にある Apache 側の OpenSSL を使います。PHP だけを更新した場合、この OpenSSL は元のままです。
- XAMPP 付属の HTTPS 用の証明書は、XAMPP 8.5.13 のものも含め、すべての XAMPP で同じ鍵です。ほかの PC から HTTPS でつなぐ場合は、自分で証明書を作り直してください（インストーラーでは、その PC だけの鍵で作ります）。
- 公式の XAMPP の `php\windowsXamppPhp` は、php.net の PHP をそのまま写したもので、どこからも使われていません。更新スクリプトはこのフォルダを変えないため、XAMPP 8.2.x では更新前の PHP 8.2.12 のファイルが残ります（Apache からは使われません）。インストーラーには入れていません。

## 開発者向け

| スクリプト | 内容 |
| --- | --- |
| `update-xampp.ps1` | `update-xampp.bat` の本体です。部品ごとのスクリプトを順に（`-Restore` では逆の順に）実行し、オプションは受け付けるスクリプトにだけ渡します。 |
| `build-package.ps1` | もとにする XAMPP（`-Base 8.2.12` か `8.5.13`）の部品を更新した一式の zip を `dist` フォルダに作ります（`-PhpOnly` で PHP だけ）。8.2.12 は公式の zip を SourceForge から取得します（SHA-256 を照合）。8.5.13 は公式がインストーラーしか配布していないため、下の手順で作った zip を `-BaseZip` で渡します（インストール先に合わせて書き換えられたパスを、公式の zip と同じ書き方に戻します）。MariaDB のデータの移行では、MariaDB を 127.0.0.1 の空いているポートで一時的に起動します。 |
| `build-installer.ps1` | `build-package.ps1` の作業フォルダから、Inno Setup（6.3 以降）でインストーラーを作ります（`-Base` は `build-package.ps1` と同じもの）。新しく入れる場合の設定の強化（`/php-cgi/` を公開しないなど）と zip 拡張は、このときにインストーラーに入れる設定ファイルだけに加えます。既存の XAMPP の更新に使う更新スクリプトと、その版の更新に使う公式の配布物（`downloads` フォルダにあるもの）も同梱します。 |
| `installer\run-update.ps1` | インストーラーが既存の XAMPP を更新するときに実行します。`update-xampp.ps1` を確認なしで実行し、画面の出力をログにも残します。 |
| `tests\smoke-test.ps1` | XAMPP 一式の zip またはインストール済みのフォルダで、Apache を `127.0.0.1:8080` / `8443` に、MariaDB を 127.0.0.1 の空いているポートに一時的に起動し、PHP、Apache、MariaDB、phpMyAdmin の動作を確かめます。`-ApplyUpdate` では、元の MariaDB にデータを書き込んで強制終了させてから更新スクリプトを適用し、データの移行と、`update-xampp.bat -Restore` で更新前とまったく同じに戻ることも確かめます。`-UpdateSetup` を付けると、更新スクリプトの代わりにインストーラーで更新します。 |
| `tests\installer-test.ps1` | インストーラーを確認用のフォルダにサイレントでインストールし、中身、インストール先のアクセス権、動作を確かめてからアンインストールします。 |
| `tests\sandbox-test.ps1` | Windows サンドボックス（使い捨ての Windows）を起動し、その中で公式の XAMPP のインストール、更新スクリプトの適用、インストーラーの確認などを行います（`tests\sandbox-inside.ps1` を中で実行します）。この PC の XAMPP やレジストリには触れません。Windows の機能の「Windows サンドボックス」を有効にしておく必要があります。 |
| `tests\ci-test.ps1` | GitHub Actions の使い捨ての Windows で、`tests\sandbox-inside.ps1` の手順を組み合わせた確認（新しく入れる、公式の XAMPP や以前のリリースからの更新など）を 1 つ行います。`C:\xampp` に XAMPP を入れるため、GitHub Actions の中でだけ動きます。 |
| `tests\tools-test.ps1` | 自動リリースの道具（ピンの読み書き、README の書き換え、入れ替えるものの決め方）を、上流の版を仮に変えて確かめます。リポジトリの写しの中だけを変えるので、この PC でも実行できます。 |
| `tools\pins.ps1` | 更新スクリプトに書いてある入れ替え先の版、ファイル名、SHA-256、URL（以下「ピン」）を、スクリプトを実行せずに読みます。試験の期待する版の既定値も、ここから決めます。 |
| `tools\update-readme.ps1` | README の版を、ピンに合わせて書き直します（`<!--v:...-->` で囲んだ箇所と、「入れ替える部品」の表）。`-Check` を付けると、合っているかだけを確かめます。 |
| `tools\ci-check.ps1`、`tools\build-release.ps1`、`tools\publish-release.ps1` | [自動リリース](#自動リリース)の各段階（上流の確認とピンの書き換え、ビルド、公開）です。共通の処理は `tools\release-common.ps1` にあります。 |

```powershell
# XAMPP 8.2.12 版
.\build-package.ps1 -Base 8.2.12
.\build-installer.ps1 -Base 8.2.12
.\tests\smoke-test.ps1 -Zip .\downloads\xampp-windows-x64-8.2.12-0-VS16.zip -ApplyUpdate

# XAMPP 8.6.0 版と 8.5.13 版（公式のインストーラーをサンドボックスに入れて書き出し、それをもとにする。8.6.0 版も同じ手順で、
# インストーラーは xampp-windows-x64-8.6.0-2-VS18-installer.exe、-Base は 8.6.0）
.\tests\sandbox-test.ps1 -Steps VcRedist, Official, Export -RunDir .\work\sandbox\official `
    -OfficialInstaller .\downloads\official\xampp-windows-x64-8.5.13-0-VS17-installer.exe `
    -VcRedist .\downloads\vcredist\vc_redist.x64.exe -ExportName xampp-windows-x64-8.5.13-0-VS17-installed.zip
.\build-package.ps1 -Base 8.5.13 -BaseZip .\work\sandbox\official\out\xampp-windows-x64-8.5.13-0-VS17-installed.zip
.\build-installer.ps1 -Base 8.5.13

# 作ったインストーラー（期待する版は、試験のスクリプトが -Base からピンを読んで決める）
$setup85 = (Get-ChildItem .\dist\xampp-8.5.13-*-setup.exe | Sort-Object LastWriteTime | Select-Object -Last 1).FullName
$setup82 = (Get-ChildItem .\dist\xampp-8.2.12-*-setup.exe | Sort-Object LastWriteTime | Select-Object -Last 1).FullName

# インストーラーの確認（サンドボックスの中で、Visual C++ ランタイムがないときに断ることも確かめる）
.\tests\sandbox-test.ps1 -Steps VcCheck, VcRedist, InstallerTest -Setup $setup85 `
    -VcRedist .\downloads\vcredist\vc_redist.x64.exe -InstallerTestArgs @{ Base = '8.5.13' }

# インストーラーでの更新の確認（公式の XAMPP 8.2.12 の zip を C:\xampp に入れ、8.5.13 版が断ることと、8.2.12 版で更新できることを確かめる）
.\tests\sandbox-test.ps1 -Steps VcRedist, OfficialZip, RefuseSetup, Update -VcRedist .\downloads\vcredist\vc_redist.x64.exe `
    -OfficialZip .\downloads\xampp-windows-x64-8.2.12-0-VS16.zip -OtherSetup $setup85 `
    -UpdateSetup $setup82 -UpdateArgs @{ ExpectUninstall = 'Absent' }

# 画面で操作したときの更新の確認（公式の XAMPP 8.5.13 の PHP を 8.5.12 に戻し、8.5.13 版のインストーラーのボタンを押して更新したあと、
# 動作を確かめる。各画面は結果のフォルダの gui-*.png に残る）
.\tests\sandbox-test.ps1 -Steps VcRedist, Official, OldPhp, GuiUpdate, Observe -VcRedist .\downloads\vcredist\vc_redist.x64.exe `
    -OfficialInstaller .\downloads\official\xampp-windows-x64-8.5.13-0-VS17-installer.exe -OldPhpZip .\downloads\test\php-8.5.12-Win32-vs17-x64.zip `
    -UpdateSetup $setup85 -ObserveArgs @{ Base = '8.5.13' }

# 自動リリースの道具の確認と、README の版がピンと合っているかの確認
.\tests\tools-test.ps1
.\tools\update-readme.ps1 -Check
```

Windows サンドボックスの中では、セットアップの画面の日本語が □ で表示されます（メッセージボックスと、更新スクリプトの画面は正しく表示されます）。

公式の XAMPP 8.5.13 のインストーラーは、SourceForge が公開している MD5（`b88f4fd2d775effe560a75957fd41502`）と一致したものを使ってください（`build-package.ps1` は SHA-256 でも照合します）。

### 自動リリース

`.github\workflows\auto-release.yml` が 6 時間ごとに上流の新しい版を調べ、自動で入れ替えてよいものがあれば、ビルド、確認、公開までを行います。

1. 上流を調べる（`tools\ci-check.ps1`）: php.net（PHP 8.6 系、8.5 系、8.2 系）、Apache Lounge（同じ版の作り直しを含む）、MariaDB（10.11 系、11.4 系）、phpMyAdmin（5.2 系）、curl.se（CA バンドル）の最新版を調べます。
   - 自動で入れ替えるのは、今と同じ系列の新しい版で、上流で公開されてから 24 時間（既定）たったものだけです。待つ時間は、リポジトリ変数 `AUTO_RELEASE_MIN_AGE_HOURS`（GitHub の Settings → Secrets and variables → Actions → Variables）で変えられます。ファイルは上流が公開している SHA-256 と照合します。
   - Apache と MariaDB は、新しい zip が Visual C++ ランタイムから読み込む関数が、今の zip より増えていないことも確かめます（増えていると、インストーラーなどが確かめるランタイムの版を見直す必要があるため）。Apache は、同梱の OpenSSL の系列が変わらないことも確かめます。
   - 入れ替えるものがあれば、更新スクリプトのピンと README の版を書き換えて、`auto-release/<タグ>` ブランチに commit します。
2. ビルドする（`tools\build-release.ps1`）: 公式の XAMPP 8.6.0 と 8.5.13 を、それぞれ新しい Windows に入れて書き出し、3 つの一式とインストーラー、更新スクリプトの zip を作り、MariaDB と phpMyAdmin のソースコードを取得します。
3. 確かめる（`tests\ci-test.ps1`）: 次のことを、それぞれ別の新しい Windows で確かめます。新しく入れる（8.6.0 版、8.5.13 版、8.2.12 版）、公式の XAMPP 8.6.0、8.5.13、8.2.12 をインストーラーで更新する（8.2.12 では、別の系列のインストーラーが断ることも）、Apache Friends が作り直した公式の XAMPP 8.5.13 をインストーラーで更新する（すでに新しい部品はそのままにすることも）、公式の XAMPP を更新スクリプトで更新する、前のリリースのインストーラーで入れた XAMPP を更新する。
4. 公開する（`tools\publish-release.ps1`）: すべて合格したら、main をそのブランチまで進め、Apache を入れ替えた場合はミラーのリリースを作ってから、`xampp-8.6.0-8.5.13-8.2.12-<日付>` のタグでリリースを公開して Latest にし、前のリリースの先頭に新しいリリースへの案内を足します。

次のものは自動では入れ替えず、`auto-release` ラベルの Issue で知らせます。公式の XAMPP の新しい版と作り直し版（Apache Friends のダウンロードページの Windows 版の表で調べ、`tools\pins.ps1` の `ReviewedBuild` より新しい作り直しを知らせます）、phpMyAdmin の新しい系列、PEAR の Archive_Tar（PEAR は終了したため、GitHub の pear/Archive_Tar のリリースで調べます）、PHP の系列のサポート終了、上流のビルドの作り方（Visual Studio の版）の変化、同じファイル名のまま SHA-256 が変わったもの、上記の確認で問題が見つかったもの。上流を調べられないときと、自動リリースが途中で失敗したときも Issue で知らせます。

- 自動のリリースには、main にあるものがそのまま入ります。main は、いつ公開されてもよい状態にしておいてください。
- 手で動かすときは、Actions の「自動リリース」の Run workflow で、`auto`（新しい版があれば公開まで）、`dry-run`（公開せずに下書きのリリースまで）、`rebuild`（今の版のままビルドと確認だけ）を選びます。待つ時間は、その回だけ変えられます（空ならふだんの設定と同じ、`0` なら待ちません）。`ci/` で始まるブランチに push すると、そのブランチで `dry-run` を行います。
- GitHub は、60 日間活動のないリポジトリの定期実行を止めます。ワークフローは実行のたびに自分を有効にし直しますが、止まったときは GitHub からメールが届くので、Actions から有効にしてください。

## ライセンス

- このリポジトリのスクリプトは [BSD 3-Clause License](LICENSE) で公開しています。
- 更新スクリプトは PHP、Apache、MariaDB、phpMyAdmin、Archive_Tar、CA バンドルのファイルを含まず、実行時にそれぞれの公式の配布元から取得します。
- インストーラーと、Releases に置いた Apache Lounge の zip には、次のソフトウェアが含まれます。それぞれのライセンスに従います（インストール先の `licenses` フォルダと、各フォルダ内のライセンス文書も参照してください）。

| ソフトウェア | ライセンス | ソースコード |
| --- | --- | --- |
| XAMPP（コントロールパネルなどのツール） | GNU GPL v2 | インストール先の `src` フォルダ |
| Apache HTTP Server <!--v:Apache-->2.4.72<!--/v-->（Apache Lounge の Windows 版） | Apache License 2.0（同梱のライブラリは各ライセンス） | [httpd.apache.org](https://httpd.apache.org/download.cgi)、[Apache Lounge](https://www.apachelounge.com/) |
| PHP <!--v:Php:8.6-->8.6.1<!--/v--> / <!--v:Php:8.5-->8.5.14<!--/v--> / <!--v:Php:8.2-->8.2.37<!--/v-->（php.net の Windows 版） | PHP License（同梱のライブラリは各ライセンス） | [php.net](https://www.php.net/downloads.php) |
| MariaDB <!--v:MariaDb:10.11-->10.11.20<!--/v--> / <!--v:MariaDb:11.4-->11.4.14<!--/v--> | GNU GPL v2 | Releases の <!--v:MariaDb:10.11:Source-->`mariadb-10.11.20.tar.gz`<!--/v-->、<!--v:MariaDb:11.4:Source-->`mariadb-11.4.14.tar.gz`<!--/v--> |
| phpMyAdmin <!--v:PhpMyAdmin-->5.2.3<!--/v--> | GNU GPL v2 | Releases の <!--v:PhpMyAdmin:Source-->`phpMyAdmin-5.2.3-source.tar.xz`<!--/v--> |
| PEAR の Archive_Tar <!--v:ArchiveTar-->1.6.1<!--/v--> | BSD License | [pear.php.net](https://pear.php.net/package/Archive_Tar)、[GitHub](https://github.com/pear/Archive_Tar) |
| CA バンドル（curl.se が Mozilla のデータから作成） | Mozilla Public License 2.0 | [curl.se](https://curl.se/docs/caextract.html)、[Mozilla の certdata.txt](https://hg.mozilla.org/mozilla-central/file/tip/security/nss/lib/ckfw/builtins/certdata.txt) |

PHP の Windows 版に同梱されている LGPL の DLL（enchant 拡張と glib）は、インストーラーに含めていません。

`build-package.ps1` で作った一式の zip には、上の表のほかに Perl、Tomcat などの部品も含まれます。人に配る場合は、各ライセンスが求める対応ソースコードの提供などの条件を満たす必要があります。

## 参考

- [Apache HTTP Server 2.4 の脆弱性一覧](https://httpd.apache.org/security/vulnerabilities_24.html)
- [Apache Lounge のダウンロード](https://www.apachelounge.com/download/)
- [PHP 8 の ChangeLog](https://www.php.net/ChangeLog-8.php)
- [php-src のセキュリティアドバイザリー](https://github.com/php/php-src/security/advisories)
- <!--v:MariaDb:10.11:Notes-->[MariaDB 10.11.20 のリリースノート](https://mariadb.com/docs/release-notes/community-server/10.11/10.11.20)<!--/v-->
- <!--v:MariaDb:11.4:Notes-->[MariaDB 11.4.14 のリリースノート](https://mariadb.com/docs/release-notes/community-server/11.4/11.4.14)<!--/v-->
- [OpenSSL のダウンロード（サポート中の版）](https://openssl-library.org/source/)
- [MariaDB のダウンロード](https://mariadb.org/download/)
- [phpMyAdmin のダウンロード](https://www.phpmyadmin.net/downloads/)
- [PHP for Windows のダウンロード](https://www.php.net/downloads.php?os=windows)
- [XAMPP for Windows（SourceForge）](https://sourceforge.net/projects/xampp/files/XAMPP%20Windows/)
- [XAMPP のダウンロード（Apache Friends）](https://www.apachefriends.org/download.html)
- [PEAR の Archive_Tar（GitHub）](https://github.com/pear/Archive_Tar)
