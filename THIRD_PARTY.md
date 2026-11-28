# Data and assets

- Payment-network SVG artwork (Visa, Mastercard, JCB, UnionPay and Discover): [Adyen payment-method logo service](https://help.adyen.com/en_SG/knowledge/payment-methods/manage-payment-methods/where-can-i-find-payment-method-logos-for-my-checkout-or-website), downloaded unchanged from `https://checkoutshopper-live.adyen.com/checkoutshopper/images/logos/{visa,mc,jcb,cup,discover}.svg`. Amex uses the complete square Blue Box from American Express's own [static asset package](https://www.aexp-static.com/cdaas/one/statics/axp-static-assets/1.8.0/package/dist/img/logos/dls-logo-bluebox-solid.svg); its two CSS class fills are inlined for Flutter SVG compatibility. Reproduce with `python tool/update_card_networks.py`. Original paths, colors and proportions are retained; presentation options add a rounded frame or outline, without recoloring the marks. Logos identify the user's selected network, are bundled offline, and remain trademarks of their respective owners; they are not covered by this application's source license.
- Transparent variants: Visa/Mastercard remove only Adyen's full white canvas, preserving every mark path and its fill. JCB uses its [official emblem](https://www.global.jcb/en/common/images/svg/jcb_emblem.svg); Amex uses its [official stacked mark](https://www.aexp-static.com/cdaas/one/statics/axp-static-assets/1.8.0/package/dist/img/logos/dls-logo-stack.svg); Discover uses its [official website mark](https://www.discover.com/content/dam/discover/en_us/global/logos/discover-logo.svg). Original CSS declarations are inlined for Flutter SVG. UnionPay uses its official [RGB artwork](https://www.unionpayintl.com/en/mediaCenter/brandCenter/artworkDownloadCenter/zip/RGB-en.zip), converting the PDF-compatible Illustrator layer to SVG and cropping out the color legend, with original vector paths/colors intact. The update script needs `python -m pip install pymupdf` only for this development-time conversion; the Flutter app has no PDF or image-processing dependency for these logos. Internal white areas belonging to the marks are preserved.
- JetBrains Mono Italic: [Google Fonts](https://github.com/google/fonts/tree/main/ofl/jetbrainsmono), SIL OFL (`assets/fonts/JetBrainsMono-OFL.txt`). Card weights use the bundled variable fonts' actual `wght` axis; italic uses the supplied italic face where available and platform font slant for faces without an italic cut.

- Noto Sans SC: Google Fonts, SIL Open Font License. `assets/fonts/OFL.txt`.
- Noto Serif SC and JetBrains Mono: Google Fonts, SIL Open Font License. `assets/fonts/NotoSerifSC-OFL.txt` and `assets/fonts/JetBrainsMono-OFL.txt`. Bundled for identical offline card typography on iOS and Windows.
- Country flags: [lipis/flag-icons](https://github.com/lipis/flag-icons), MIT; `assets/licenses/flag-icons.txt`. Offline 4:3 SVG assets cover all 245 phone regions. Ascension/Tristan da Cunha use the repository's `sh-ac`/`sh-ta` territory flags, stored under the region codes. No emoji, remote flag requests, or raster substitutes.
- The US flag's SVG marker is expanded into 50 local path instances at the original coordinates for flutter_svg compatibility; original vector geometry and colors are retained (`tool/import_flags.py`).
- Offline phone calling codes: Google libphonenumber metadata, Apache-2.0. Source: https://github.com/google/libphonenumber/blob/master/resources/PhoneNumberMetadata.xml ; license: `assets/licenses/libphonenumber.txt`.
- Region display names: Unicode CLDR, Unicode License. Source: https://github.com/unicode-org/cldr-json ; license: `assets/licenses/cldr.txt`.
- Calling-code/name snapshot refreshed with `python tool/update_regions.py` on 2026-11-07. No operator inference is made from number prefixes.
- Website icons are fetched only on user action from the selected site and its declared icon URLs. No third-party favicon aggregation service is used. Downloaded raster data is encrypted with the vault and used offline afterwards.

## Email provider presets

The following artwork identifies the user's selected provider and is bundled for offline use. The marks belong to their respective owners. The table links to the original brand or publisher resources. PNGs derived from ICO or App Store artwork retain the original colors and artwork. Zoho uses the signet paths from its official SVG with the original CSS fills inlined. The generic education and work preset uses the in-app envelope icon.

| Asset | Source |
| --- | --- |
| gmail.svg | [Google Workspace](https://www.gstatic.com/images/branding/productlogos/gmail_2026/v2/web/192px.svg) |
| outlook.svg | [Microsoft Office CDN](https://res-1.cdn.office.net/files/fabric-cdn-prod_20230815.001/assets/brand-icons/product/svg/outlook_48x1.svg) |
| icloud.png | [Apple iCloud](https://www.icloud.com/favicon.ico) |
| qq.png | [Tencent QQ Mail](https://res.wx.qq.com/t/webmail/webmail/res/images/qqmail_favicon_96h.8d124a7.png) |
| netease.png | [NetEase Mail](https://mail.163.com/favicon.ico) |
| yahoo.png | [Yahoo Mail](https://s.yimg.com/cv/apiv2/default/hp/favicon.ico) |
| proton.svg | [Proton Mail WebClients](https://github.com/ProtonMail/WebClients/blob/main/applications/mail/src/assets/favicons/favicon00.svg) |
| tuta.svg | [Tuta](https://tuta.com/favicon/logo-favicon.svg) |
| fastmail.svg | [Fastmail](https://www.fastmail.com/favicon.svg?v=5843ac65) |
| zoho.svg | [Zoho Mail](https://www.zohowebstatic.com/sites/zweb/images/productlogos/mail.svg) |
| gmx.png | [GMX](https://s.uicdn.com/mail-int/mailint/1.531.0/assets/favicon_gmxcom.ico) |
| yandex.png | [Yandex Mail](https://mail.yandex.ru/favicon.ico) |
| mailru.png | [Mail.ru](https://imgs2.imgsmail.ru/static/logo/rebranding/logo_favicon.png) |
| aol.png | [AOL Mail](https://mail.aol.com/f/apple-touch-icon.png) |
| mailcom.png | [Mail.com](https://s.uicdn.com/mail-int/mailint/1.531.0/assets/favicon.ico) |
| hey.png | [HEY](https://www.hey.com/assets/images/general/apple-touch-icon.png) |
| naver.png | [NAVER](https://s.pstatic.net/static/www/nFavicon96.png) |
| daum.png | [Daum Mail](https://t1.daumcdn.net/daumtop_deco/images/pctop/2023/service/ico_mail_260220.png) |
| sohu.png | [Sohu Mail](https://1cbbb2d148753.cdn.sohucs.com/e0de4a/img/favicon.66dcaa54.ico) |
| sina.png | [Sina Mail](https://2008mail.sina.com.cn/images/mobile/icon_touch.png) |
| 139.png | [China Mobile's 139 Mail App Store artwork](https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/03/db/21/03db21b3-a382-e7f7-300a-e7a5c7ba6d0a/AppIcon-0-1x_U007epad-0-11-0-P3-85-220-0.png/100x100bb.jpg) |
| 189.png | [China Telecom's 189 Mail App Store artwork](https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/fd/83/04/fd83049a-69ae-64e7-cf80-188416420c88/AppIcon-0-0-1x_U007emarketing-0-8-0-0-sRGB-85-220.png/100x100bb.jpg) |
| 21cn.png | [21CN Mail](https://mail.21cn.com/favicon.ico) |
| ali.png | [Alibaba Mail](https://mail.aliyun.com/static/0.2.8/images/favicon.ico) |
