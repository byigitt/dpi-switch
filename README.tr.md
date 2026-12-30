# DPI Switch

[English](README.md) | Türkçe

[SpoofDPI](https://github.com/xvzc/SpoofDPI)'yi menü çubuğundan açıp kapatan bir macOS uygulaması. Ağının bağlantıları inceleyerek (DPI) engellediği siteleri açar, örneğin Türkiye'de Discord'u.

Bu projenin SpoofDPI veya Discord ile bir bağı yoktur.

## Kurulum

macOS 14 veya üstü, [Homebrew](https://brew.sh) ve Swift 6 içeren Xcode ya da Command Line Tools gerekir.

```bash
brew install spoofdpi
git clone https://github.com/byigitt/dpi-switch && cd dpi-switch && ./install.sh
```

Betik uygulamayı derler, `/Applications` klasörüne kopyalar ve açar. Güncellemek için yeniden çalıştır.

## Kullanım

Menü çubuğundaki kalkana tıkla:

- **DPI Switch**: engel aşmayı açar veya kapatır. Uygulama bu seçimi sonraki açılışta hatırlar.
- **Discord'u Aç**: gerekiyorsa engel aşmayı açar, sonra Discord'u başlatır. Discord güncelleme ekranında takılı kaldıysa önce ondan çık.
- **Oturum Açılınca Başlat**
- **Çık**: engel aşmayı kapatır ve uygulamadan çıkar.

Discord'u Dock'tan değil bu menüden aç. Discord'un güncelleyicisi sistemin proxy ayarına bakmaz, bu yüzden uygulama proxy'yi ona ayrıca verir.

## Nasıl çalışır?

Uygulama açıkken SpoofDPI'yi boş bir yerel portta çalıştırır, SpoofDPI de kendini etkin ağın otomatik proxy'si yapar. DNS sorguları HTTPS üzerinden `1.1.1.1` adresine gider. Her TLS bağlantısının ilk paketi birer baytlık parçalarla (`chunk:1`) gönderilir, böylece filtre site adını göremez.

Kapattığında, çıktığında veya uygulama çöktüğünde proxy ayarı kapatılır. SpoofDPI çökerse veya ağ değişirse yeniden başlatılır. Kendi otomatik proxy (PAC) ayarın varsa yerine bu ayar geçer ve eskisi geri yüklenmez.

## Sınırlar

- VPN değildir: IP adresin değişmez, trafiğin ayrıca şifrelenmez.
- Yalnızca sistem proxy'sine uyan trafiği kapsar. Discord'da ses UDP kullanır ve buradan geçmez. Ses bağlanmazsa VPN veya Cloudflare WARP kullan.
- Her ağ farklı filtreler, `chunk:1` seninkinde çalışmayabilir. Çalışan seçenekleri `spoofdpi livetest` bulur, `Sources/DPISwitch/Engine.swift` içinden değiştirebilirsin.

## Lisans

[MIT](LICENSE)
