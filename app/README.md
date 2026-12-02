# MyGarden — Aplicativo

Aplicativo desenvolvido em Flutter para acompanhar plantas e organizar os cuidados com um jardim. Projeto de uso pessoal, com foco em Android.

## Funcionalidades atuais

- Cadastro, edição e remoção de plantas.
- Escolha e alteração do ícone da planta entre hortelã, cidreira e cebolinha.
- Visão geral do jardim com umidade real da planta vinculada ao ESP32 e dados simulados nas demais.
- Monitoramento com gráficos e histórico local persistente por planta, com filtros de período e opção Tudo.
- Botão para apagar todo o histórico da planta selecionada, com confirmação e preservação do cadastro.
- Controle manual e parada da bomba real, com rega automática local controlada pelo ESP32.
- Simulação preservada para plantas sem dispositivo físico.
- Configuração do nome do jardim e exibição da temperatura.
- Temas claro, escuro e do sistema, com ícones e tela de carregamento.
- Salvamento local dos cadastros e preferências.

**O MyGarden 1.1.0 pode controlar o ESP32.** Em Configurações → Sensores e dispositivos, informe o IP que aparece no monitor do ESP32, copie o valor de `MYGARDEN_API_TOKEN` de `firmware/include/secrets.h` e escolha a planta vinculada. Em Monitoramento aparecem umidade e estado reais; em Irrigação há pulso manual de 1 a 10 segundos (padrão de 5 segundos), mesmo com solo úmido, parada e opção para ativar ou pausar a rega automática local. O app não precisa ficar aberto para a rega automática. Leituras e irrigações são gravadas localmente e recuperadas ao reabrir o aplicativo; registros anteriores de simulação são preservados e identificados pela origem.

Em **Configurações → Configurações de irrigação**, ajuste a umidade de início, o alvo, a duração máxima de cada pulso, o descanso, a frequência de avaliação e a espera manual. O firmware 0.4.0 guarda as configurações e conduz o ciclo com o app fechado. A tela de irrigação mostra o tempo restante informado pela placa e permite interromper o pulso.

O histórico fica em uma base local separada das preferências (arquivo no Android e IndexedDB no navegador), sem limite automático de 500 leituras ou 200 irrigações. Excluir uma planta remove seus registros; excluir dados/desinstalar o app pode apagá-los. Não há backup ou sincronização em nuvem. Na web, cada navegador e endereço possui seus próprios registros. Falhas ao salvar são indicadas no app e os registros pendentes são tentados novamente ao atualizar, enquanto a sessão permanece aberta.

## ESP32 e limites

O [firmware C++ do ESP32](../firmware/README.md) 0.2.2 foi testado com água real. O app usa HTTP na mesma rede Wi-Fi para ler estado e enviar comandos; o token é salvo nas preferências locais do celular e não é criptografado pelo app. Use somente rede local de confiança. O app valida `plantId` e `deviceId` para não vincular outra placa ao mesmo cadastro. O ESP32 ainda depende do USB do computador na montagem atual; para uso independente falta alimentar a entrada USB do DevKit a partir da fonte de 5 V, com a polaridade e capacidade verificadas. Veja o [protocolo](../firmware/API.md) e os [detalhes da integração](../firmware/INTEGRACAO_APP.md).

## Executar o projeto

Execute os comandos nesta pasta (`app/`), com o Flutter instalado e um dispositivo Android conectado:

```bash
flutter pub get
flutter run
```

Para executar os testes:

```bash
flutter test
```

O projeto também possui suporte web para testes da interface no computador.

Para testar a persistência em um Android de testes, execute as duas fases em ordem:

```bash
flutter test --no-uninstall integration_test/history_persistence_android_test.dart --dart-define=historyValidationPhase=write
flutter test --no-uninstall integration_test/history_persistence_android_test.dart --dart-define=historyValidationPhase=read
```

Use sempre `--no-uninstall`: sem essa opção, o Flutter desinstala o aplicativo ao finalizar cada teste, apagando também os dados locais. As fases usam registros próprios de validação. Depois, reinstale a versão normal como atualização, sem desinstalar o app.
