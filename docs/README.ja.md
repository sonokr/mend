# Mend

**まだ見える画面を、使いやすく。**

Mendは、右端が破損した画面でRectangleのウィンドウ配置に余白を加える、Hammerspoon用のSpoonです。独立したMacアプリではなく、HammerspoonとRectangleの両方を使います。

## できること

- 利用者が対象ディスプレイと右端の余白を選べます。特定のMacの識別子は入っていません。
- 対象ディスプレイが主画面のときだけ余白を適用します。ほかの画面が主画面のときは追加の右余白を0にします。
- Rectangleの標準機能を使うため、ショートカットでも端へのドラッグでも、最初から余白を反映した配置になります。
- メニューと `Control + Option + Command + B` で保護を切り替えます。
- メニューバーの見える場所に移動できる時計を表示します。保護オフでも時計は表示できます。
- Rimと共通のピクセルグリッド・インク色・アイボリー・ミント色で、小さな絆創膏のマークとドット数字の時計を表現します。メニューバーでは明暗に追従する単色表示です。Rimと同じ18ptの枠・2ptのドットに揃え、ベクター画像から表示先の解像度で描画し、ビットマップの拡大縮小を避けます。
- 変更前のRectangle設定を保存し、メニューから戻せます。

## 新しいMacで簡単に導入する

依存アプリを自動でインストールする場合は、先に [Homebrew](https://brew.sh/) を導入します。その後、このリポジトリをダウンロードするか、以下を実行してください。

```sh
git clone https://github.com/sonokr/mend.git
cd mend
python3 scripts/install.py          # 変更せず、実施内容を確認
python3 scripts/install.py --apply  # 必要なアプリとMendを導入
```

インストーラーは、未導入のHammerspoonとRectangleを入れ、Spoonを配置し、使用中のHammerspoon設定にMendを読み込む小さなブロックを追加します。既存の設定は残し、変更前のファイルをバックアップします。再実行しても読み込みブロックを重複させません。

最後にHammerspoonを起動、または **Reload Config** を選び、初回の権限確認を済ませて、自分のディスプレイを選んでください。権限の許可と対象ディスプレイの選択は自動化しません。

アプリを手動で入れる場合は `--apply --skip-deps`、設定ディレクトリを指定する場合は `--config-dir PATH` を使えます。`init.lua` がシンボリックリンクの場合や、旧版の個人用Mendスクリプトが残っている場合は、自動変更を止めて手動導入を案内します。

## 手動での導入

1. [Hammerspoon](https://www.hammerspoon.org/) と [Rectangle](https://rectangleapp.com/) をインストールします。Rectangleの初回設定とアクセシビリティ許可を済ませてください。
2. 公開済みリリースがある場合は `Mend.spoon.zip` をダウンロードして展開し、`Mend.spoon` をダブルクリックして取り込みます。ソースから使う場合は、このフォルダをHammerspoonの設定ディレクトリ内の `Spoons` にコピーします。
3. 既存の `init.lua` に以下を追加します。ファイル全体を置き換えないでください。

```lua
hs.loadSpoon("Mend")
spoon.Mend:start()
```

4. Hammerspoonの設定をリロードし、Mendの **Choose Display** から自分のディスプレイを選びます。初回は選ぶまでRectangleの設定を書き換えません。
5. **Right Edge** から余白を調整します。割合は画面の論理幅に対する比率です。cm単位ではありません。
6. `Command` を押しながらMendのアイコンを左へドラッグして、時計ごと見える位置へ動かしてください。Thawなどで隠れる場合は、常に表示するグループへ移動します。

## 設定例

```lua
hs.loadSpoon("Mend")
spoon.Mend:configure({
    rightFraction = 0.05,
    showClock = true,
    clockStyle = "pixel", -- "system" で通常の文字表示
    clockFormat = "%H:%M",
    hotkey = { { "ctrl", "alt", "cmd" }, "B" },
    restartRectangle = true,
}):start()
```

メニューで選んだ設定は、このMacのHammerspoon設定に保存されます。`configure` で指定した項目は、保存された値より優先されます。ほかの人のディスプレイUUIDをコピーする必要はありません。

**Clock Style → Pixel** は追加フォントなしのドット数字、**System** は通常の文字表示です。独自の日時形式に英字などが含まれる場合は文字表示へ切り替え、情報を省略しません。ツールチップとメニュー内には文字でも時刻を表示します。

メニューの選択をそのまま使いたい場合は、`configure` を省いて `spoon.Mend:start()` だけにしてください。`init.lua` に明示した項目はリロードのたびにメニューの選択を上書きします。また、明示設定も保存されるため、行を削除するだけでは直前の値は消えません。

## 仕組みと対象範囲

Mendが変更するのはRectangleの `screenEdgeGapRight` と `screenEdgeGapsOnMainScreenOnly` の2項目です。値が変わったときはRectangleを通常終了・再起動し、新しい余白を読み込ませます。その間、Rectangleのショートカットが短時間使えなくなることがあります。

ウィンドウを監視して後から動かす処理はありません。すでに開いているウィンドウは、Rectangleで配置し直すと余白が反映されます。macOS標準の整列や、手動での移動には適用しません。

右端用の機能です。選んだ画面が副画面のままの場合や、左・上・下の破損には対応していません。標準のメニューバーの時計を移動する機能でもありません。

Rectangleの「主画面だけに余白を適用する」フラグは全方向の余白で共通です。保護中は、もともとの上・下・左の余白も主画面だけに適用されます。それらの余白の値自体は変えず、保護が無効になったときにフラグを保存済みの元の値へ戻します。

## 元に戻す・削除する

1. **Restore Previous Rectangle Settings…** を選び、確認して元の設定に戻します。
2. `init.lua` のMendを読み込む行を削除します。
3. Hammerspoonをリロードしてから `Mend.spoon` を削除します。

`spoon.Mend:stop()` はメニューなどを終了しますが、Rectangleの設定は戻しません。通常のリロードごとに余白が行き来するのを避けるためです。削除する前に、必ずメニューから復元するか `spoon.Mend:restoreRectangle()` を実行してください。

以前の個人用スクリプトから移る場合は、古いスクリプトとSpoonを同時に動かさないでください。古い `dofile(...)` 行を外してリロードしてからSpoonを使います。保存する元設定は、Spoonが最初に変更する時点の設定です。

復元に失敗した場合は、それ以上の自動変更を止めて、復元の再実行を待ちます。Rectangleの再起動が中断された場合は、次回のMend起動時に再開します。通常終了が3秒以内に完了しないなどのエラーが出たときは、Rectangleを手動で起動し直してください。

復元データ自体が壊れている場合の復旧方法は、英語READMEの [Restore & uninstall](../README.md#restore--uninstall) に記載しています。元の設定が分からないまま推測して書き戻すことはしません。

## 公開内容とプライバシー

公開するのはコード、手順、テスト、配布用ZIPの作成スクリプトです。利用者のディスプレイUUID、Hammerspoonの設定データ、認証情報は含めません。Mend自身は通信しません。

動作確認の範囲は [VERIFICATION.md](../VERIFICATION.md) を参照してください。

## ライセンス

[MIT](../LICENSE) © 2026 sonokr。HammerspoonとRectangleは別のプロジェクトです。
