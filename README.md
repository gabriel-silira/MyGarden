# MyGarden

Projeto pessoal para acompanhar plantas e organizar os cuidados com um jardim, reunindo o aplicativo Flutter e o firmware C++ do protótipo ESP32.

## Organização

```text
app/        Aplicativo Flutter para Android, com suporte web para testes
firmware/   Firmware C++ ESP32 e protocolo local usado pelo aplicativo
```

## Aplicativo 1.1.0

- Cadastro, edição e remoção de plantas.
- Escolha de ícone por planta: hortelã, cidreira ou cebolinha.
- Umidade real da planta vinculada ao ESP32; outras plantas podem usar o simulador.
- Exclusão manual do histórico de uma planta, com confirmação, mantendo seu cadastro.
- Rega automática local pelo ESP32 e controle manual/parada pelo app; simulação para plantas não vinculadas.
- Temas claro, escuro e do sistema.
- Salvamento local dos cadastros e preferências.

**A hortelã pode ser vinculada ao ESP32** em Configurações → Sensores e dispositivos, informando o IP e o token local. O app mostra a umidade real, o estado da bomba, permite um pulso manual de 1 a 10 segundos (padrão de 5 segundos), parada e ativação da rega automática. O ESP32 decide a rega automática mesmo com o app fechado. O histórico do app continua salvo neste dispositivo; outras plantas podem permanecer simuladas.

Em **Configurações → Configurações de irrigação**, ajuste a umidade de início, o alvo, a duração máxima de cada pulso, o descanso, a frequência de avaliação e a espera manual. O firmware 0.4.0 guarda as configurações e conduz o ciclo com o app fechado. A tela de irrigação mostra o tempo restante informado pela placa e permite interromper o pulso.

O histórico não expira automaticamente. Excluir uma planta remove seus registros. Não há backup em nuvem: desinstalar o app ou limpar seus dados pode apagar o histórico. Na prévia web, os registros pertencem ao navegador e endereço usados, sem sincronização com o celular.

## Executar o aplicativo

Com Flutter instalado e um dispositivo Android conectado:

```bash
cd app
flutter pub get
flutter run
```

Os comandos Flutter devem ser executados dentro de `app/`. Consulte o [README do aplicativo](app/README.md) para mais detalhes.

## ESP32 e alimentação

O [firmware C++ do ESP32](firmware/README.md) 0.2.2 foi gravado e a rega automática foi observada fisicamente: a bomba enviou água e parou quando a leitura atingiu o alvo. O app Android foi instalado por cima da versão anterior e a hortelã foi vinculada ao dispositivo. Para funcionar **sem o computador**, o ESP32 ainda precisa receber 5 V pela própria entrada USB a partir da fonte externa; a ligação exata depende do conector da fonte. Consulte o [protocolo](firmware/API.md) e os [detalhes da integração](firmware/INTEGRACAO_APP.md).
