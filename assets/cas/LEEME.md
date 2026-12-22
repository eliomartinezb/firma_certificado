Certificados raíz y subordinados de entidades de certificación acreditadas por
ARCOTEL, en formato DER con extensión `.cer`.

Todo certificado de esta carpeta pasa a ser de confianza para la app: compruebe
su huella SHA-256 con la entidad emisora antes de agregarlo, y anótelo aquí.

Obtenidos el 21 de diciembre de 2026:

| Archivo | Origen y comprobación | SHA-256 |
|---|---|---|
| alpha-raiz-2023.cer | http://secure.globalsign.com (URL del propio certificado; comprobada también por https) | `36a9f77f04cf858164c446552acd74f4d20e79a999cf5cdb7a9d6d4053d2f416` |
| alpha-raiz-2024.cer | http://secure.globalsign.com (URL del propio certificado; comprobada también por https) | `b474ffb9244470a0482d4c1519f8a41169121c710d3bb04a55fbe046e1ca6e0a` |
| alpha-sub-2024.cer | Copia de terceros [1]; firmada por alpha-raiz-2024 | `798bd49172c696bcb545b575a6d34b7546836b566621df326374cccbf1bb8f8d` |
| anfac-raiz-2019.cer | https://crl.anf.es/certificates-download/ | `0f361d8b258123ea9bb84dd3f2c821c0285479626e1185e12f1a04b85546e459` |
| anfac-raiz-2024.cer | https://crl.anf.es/certificates-download/ | `2cffd0682dc8354c861b3be82c4a53a2746848192d2d7fc56d33e3be7a291005` |
| anfac-sub-2019.cer | https://crl.anf.es/certificates-download/ | `7d0a3123ce51a38333ed75b0d2d20c877f29671f7b38ac453e0c730b86a8cc9b` |
| anfac-sub-2025.cer | https://crl.anf.es/certificates-download/ | `95cb3fa7a322756c2f16f24ddc6728aa12841bd6f98eb74304c7868690c9a1e5` |
| argosdata-ca1.cer | https://signare.argosdata.com.ec/public/certificates/ | `d91166c25d2e4a820e60a4687a77ceab6920a01ff79eb48fce75678d570e6867` |
| argosdata-raiz.cer | https://signare.argosdata.com.ec/public/certificates/ | `aaf7700654779e09dd8e380776022b24f6dde672f50cf82f88406ab7b01bde39` |
| bce-raiz.cer | Copia de terceros [1]; su clave firma la CRL de http://www.eci.bce.ec/CRL/cacrl.crl | `11c7c59be9d21d216f0e8151378d53d03b314060559adc49da161ec4f7829bec` |
| bce-sub-2011.cer | Copia de terceros [1]; firmada por bce-raiz | `40a3239eea754090f996d7e5bf0690f2880b6f44bd531854f0a3fdb9d1564f77` |
| bce-sub-2019.cer | Copia de terceros [1]; firmada por bce-raiz | `fae2441b470fed69cce8629848941cd7930a86f35f6ad9a68d7fa717a26ee2d1` |
| datil-corta-duracion2.cer | Copia de terceros [1]; su clave firma la CRL de crl.datil.com | `9da27817ac4b682ea10303d3e0e101c3b972b674a5feddae702ca73af7ce1005` |
| datil-corto-plazo.cer | https://datil.com/certificados | `2576beaa3114305ab251269d4de568c4bdd69e9789cdb00aba46ba521554c3b5` |
| datil-raiz.cer | https://datil.com/certificados | `401574c5215ed1d6f35575ea515a3bf3a0a03325307f6f01a59f4769563d74f9` |
| datil-sub.cer | https://datil.com/certificados | `5ccb79819ff09501ca1f96db93dae966211c34feaf4898f6e3097d91f9f679cd` |
| datil-sub2.cer | Copia de terceros [1]; su clave firma la CRL de subca-2-crl.datil.com | `903f8e3abf231f7af1530f5a959cc8c1f18891b29202b717da3ccc0df319e0c3` |
| eclipsoft-raiz.cer | https://firmas.eclipsoft.com | `e40c3ce550fc7499766896148a19c187d3614efac701fa47301bd9d52622c1f9` |
| eclipsoft-sub01.cer | https://firmas.eclipsoft.com | `f7e935e99487f2272795b0887f812bef9aeed895056335ce0cba48387030c33a` |
| firmasegura-raiz.cer | https://firmaseguraec.com | `a190ea602f4503c6f78f194a5277dd0cf9b3142c35571afae9dedd58a44f3465` |
| firmasegura-sub.cer | https://firmaseguraec.com | `ebd30e6bc02d0e74b1385b6d1f853dd656463c90d9af62994fc499b12c650752` |
| judicatura-raiz.cer | Copia de terceros [1]; su clave coincide con el subjectKeyIdentifier de la DPC v5 de icert.fje.gob.ec y firma sus CRL | `a434953dc5a028313d9e07b8cfefdf5a47b08e2d353bffb854a52360d6ef00c6` |
| judicatura-sub.cer | Copia de terceros [1]; su clave coincide con el subjectKeyIdentifier de la DPC v5 de icert.fje.gob.ec y firma sus CRL | `634b37f273657a024ee0ddcfdbf14728537dc37dbae705373057331ae5069637` |
| letmi-ecdsa.cer | https://certs.letmi.app; emitida por la raíz GSE ECDSA de Colombia, que no se incluye | `d4175b00b88b25dddd565462db7b21263da5e1af5c4daace893689abe2532132` |
| letmi-raiz.cer | https://certs.letmi.app; huella publicada en su DPC v5 | `a5eddca58c5156bbaaf320127ae7663232661a4fa223fb712152969485e74535` |
| letmi-sub.cer | https://certs.letmi.app; huella publicada en su DPC v5 | `d1ed59233bd34efe6b97d64cd4c16994151f0e8dcd8da3ce27f124ccc3614d8f` |
| registrocivil-sub.cer | Copia de terceros [1]; su clave firma la CRL de https://firma.registrocivil.gob.ec/downloads/crl.crl | `10fea413c8f3dae479c498f651d709d28faf1e19819500fbb557fe982416becf` |
| securitydata-raiz.cer | https://www.securitydata.net.ec/ayuda-security-data-ecuador/ | `fc8d6968851e6dc8c4be8fe8962e52d85ad32c90cd7b0d7fb6376c7a165c0e2a` |
| securitydata-raiz2.cer | https://www.securitydata.net.ec/ayuda-security-data-ecuador/ | `503b5960fa8cc58f3367642a911fd8f8277e474d6891637fe56ca2a69f069cbd` |
| securitydata-sub.cer | https://www.securitydata.net.ec/ayuda-security-data-ecuador/ | `d287640ae72f680b69b135b17df103ee1f268046665052255057a80dae29ddec` |
| securitydata-subca1.cer | https://www.securitydata.net.ec/ayuda-security-data-ecuador/ | `621b18b2738b6102ad61f77a675f9d169c86d0ce55087bd7c92a89c09defa830` |
| securitydata-subca2.cer | https://www.securitydata.net.ec/ayuda-security-data-ecuador/ | `6bd1035a0b907aaca0374a18c96e26665bd57cd3b9ce7413096aa5479858ebc0` |
| uanataca-ca2-2016.cer | https://web.uanataca.com/ec/certificados-ca/ | `00ff2ff2efba98c6b023ad1035559a606dd9fc48a39d3407cc07a678379a7909` |
| uanataca-ca2-2021.cer | https://web.uanataca.com/ec/certificados-ca/ | `15ceab339144d48d352eef1c227f4d2ef4fc1756dead602c22be32d52100e69a` |
| uanataca-raiz.cer | https://web.uanataca.com/ec/certificados-ca/ | `44607b3d0ebd0d2bf181cb62f3cea9766dbb6718743f55b153a320ea99dfb5a6` |

[1] https://github.com/polluxdata/firmaec-cli

`securitydata-sub` y `bce-sub-2011` están vencidos; sirven para verificar
documentos firmados mientras estaban vigentes.

Pendientes, por no haber podido confirmar que las copias halladas sean
auténticas: Corpnewbest, Lazzate, Primecorelat, Darkcam, Appfirmas, la raíz de
Registro Civil, la raíz 2 de Datil y los certificados de 2026 de ArgosData.
