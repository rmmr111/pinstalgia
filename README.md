<img src="docs/icone.svg" width="72" alt="">

# Pinstalgia

A lightweight app/PC program to create travel logs and plan trips, with no account needed and no data sharing.

**[Ver a página e descarregar](https://rmmr111.github.io/pinstalgia/)** · [Todas as versões](https://github.com/rmmr111/pinstalgia/releases) · [Apoiar no Ko-fi](https://ko-fi.com/rmmr111)

![A Pinstalgia no Windows, com o mapa à esquerda e o diário à direita](docs/img/pc-claro.webp)

Planos e diário de viagem para Android e Windows. Sem conta, sem anúncios e a funcionar sem rede.

- Mapas com o percurso de cada viagem, de carro, autocarro, comboio, avião, barco ou a pé
- Diário por dia e por sítio, com fotografias
- Exporta em PDF, em imagem e em formatos que outras apps de mapas leem
- Sincroniza o telemóvel com o PC pelo Wi-Fi, sem passar por nenhum servidor
- Partilha uma viagem com quem também usa a app, num ficheiro: só o plano, com o diário ou com as fotografias
- Mapas de cidades e de países para usar sem rede

*The app itself is in Portuguese for now.*

## Privacidade

As viagens, as notas e as fotografias ficam nos teus aparelhos. A internet serve para procurar moradas (Photon e Nominatim) e para trazer mapas (OpenFreeMap). Esses serviços recebem o que se procura e as zonas do mapa que se abrem. As ruas automáticas podem desligar-se em ••• > Mapas.

A sincronização por Wi-Fi é assinada com um código, mas não é encriptada. Usa-a numa rede em que confies.

## Compilar

É preciso o [Flutter](https://docs.flutter.dev/get-started/install). Na primeira vez:

    flutter create --org pt.ricardo --project-name pinstalgia --platforms=android,windows .
    flutter pub get

O primeiro comando completa as pastas `android` e `windows` e não mexe nos ficheiros que já existem. Depois:

    flutter test
    flutter run

Sem a chave de assinatura, a versão de Android instala-se como **Pinstalgia teste**, uma app à parte que não toca nas viagens da verdadeira.

`publicar.ps1` prepara o APK assinado, o instalador e a pasta comprimida do Windows.

## Registos

Os avisos da app começam por `PINSTALGIA_`. No Android: `adb logcat -s flutter`.

## Licença

O código está sob a [GNU General Public License, versão 3](LICENSE).

Os dados e os desenhos têm licenças próprias, com a lista completa em [assets/licencas.txt](assets/licencas.txt) e na app, em Créditos e licenças:

- Mapa, estradas e ferrovias: Natural Earth, domínio público
- Costa ao pormenor: GSHHG, LGPL 3
- Ruas e moradas: © contribuidores do OpenStreetMap, ODbL
- Localidades: GeoNames, CC BY 4.0
- Monumentos: Wikidata, CC0
- Bandeiras: flag-icons, MIT
- Ícones: Maki, Temaki, Pinhead, Tabler e outros
- Letra: Newsreader, SIL Open Font License 1.1
