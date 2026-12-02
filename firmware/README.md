# MyGarden — firmware ESP32

Firmware C++ para o protótipo com **um sensor capacitivo de solo e uma bomba**, integrado ao aplicativo Flutter pela rede Wi-Fi local.

O sensor no GPIO34 foi calibrado com ADC 3300 (seco) e 1900 (úmido). O módulo BESTEP JQC3F-03VDC-C, com seletor em HIGH, foi testado no GPIO26. Em 27/11/2026, a rega automática foi gravada; o ESP32 registrou um pulso de 8668 ms encerrado ao atingir o alvo e o usuário confirmou que saiu água. Não há sensor de fluxo ou confirmação elétrica dos contatos: essa observação física confirma aquele teste específico.

## Funções do firmware

### Teste manual sem o app

No Windows, com o ESP32 e o computador na mesma rede, abra `tools/testar_bomba.cmd`. O programa lê o token do `include/secrets.h` local, pede o IP do ESP32 (Enter usa o IP do teste de bancada), uma duração de 1 a 5 segundos e a confirmação `LIGAR`. O firmware aceita pulsos manuais de 1 a 10 segundos, exige sensor válido/calibrado e aplica a espera configurada entre pulsos (60 segundos de fábrica), mas não dependem do descanso autônomo configurado nem do percentual de umidade. O orçamento combinado de comandos manuais e automáticos é de 120 segundos por hora. O script confirma a conclusão, envia parada/desarmamento e não repete um comando que perdeu resposta.

Use `tools/parar_bomba.cmd` para pedir parada e desarmamento antes do prazo. Se a comunicação falhar ou a bomba não parar, desligue fisicamente a fonte externa de 5 V. A bomba precisa estar submersa e a saída de água direcionada antes do teste. O IP mostrado é o da bancada e pode mudar; digite o novo IP exibido no Monitor quando necessário. Esses comandos não conectam o app; a rega autônoma depende de `MYGARDEN_AUTONOMOUS_ENABLED=1` no firmware gravado.

- **Leitura de umidade:** recebe o sinal do sensor no GPIO34, filtra as amostras e calcula uma porcentagem relativa após a calibração.
- **Calibração persistente:** salva as referências seca e úmida em NVS, preservando-as ao desligar o ESP32.
- **Comunicação Wi-Fi:** oferece API HTTP local para consultar leituras, estado, calibração e comandos de irrigação.
- **Controle da bomba:** aciona o relé pelo GPIO26 em pulsos limitados, com armamento explícito, intervalo e orçamento de tempo de funcionamento.
- **Parada local:** interrompe o comando por prazo, alvo de umidade, leitura inválida ou antiga, perda de rede, expiração do armamento ou pedido de parada.
- **Validação dos comandos:** exige autenticação e vínculo à única planta configurada; identifica comandos repetidos para não acionar a bomba novamente.
- **Consulta de eventos:** informa o estado da execução, a duração observada e o motivo da parada para o futuro histórico do app. Os oito comandos recentes ficam em memória, sem histórico permanente no ESP32.
- **Irrigação autônoma:** quando habilitada, o próprio ESP32 detecta solo seco por 30 segundos, aplica um pulso de até 30 segundos e aguarda o descanso configurado antes de outro pulso (padrão de 15 minutos). Funciona sem o app aberto.
- **Irrigação manual e controle pelo app:** permite pulsos de 1 a 10 segundos, inclusive com solo úmido; oferece parada e liga/desliga da automação local.

A bomba vem desabilitada no arquivo de exemplo; a instalação real foi configurada e gravada após os testes. A temperatura é informada como ausente, pois esse circuito não possui sensor de temperatura. O app usa leituras reais para a planta vinculada e simulação para as demais.

## Circuito e escopo

| Componente / função | Ligação ao ESP32 |
|---|---|
| Sensor capacitivo v1.2, AOUT | GPIO34, entrada ADC |
| Relé de um canal, IN | GPIO26, saída digital após confirmar o nível ativo |
| Alimentação do sensor e do módulo relé | Barramento de 3,3 V do DevKit |
| Referência do sensor e do módulo relé | GND do DevKit |
| Alimentação do ESP32 | Entrada USB do DevKit, com 5 V regulados |
| Potência da bomba | Fonte externa 5 V / 2 A → COM → NO → bomba |

Para usar **uma única fonte de 5 V**, divida sua saída positiva em dois caminhos: um para o COM do relé e outro para um conector USB que alimente o ESP32. O negativo da fonte vai ao negativo da bomba e ao retorno do conector USB. Assim, o ESP32 recebe 5 V pela própria entrada USB e fornece 3,3 V ao barramento de controle. Não ligue 5 V ao pino 3V3. Confira o tipo de conector USB e a polaridade antes de energizar; não alimente o mesmo USB simultaneamente pelo computador e pela fonte. A capacidade de 2 A precisa suportar também a partida da bomba e o consumo do ESP32.

O negativo da bomba retorna ao negativo da fonte externa. O diodo 1N4007 fica em paralelo com a bomba, com **cátodo/faixa no positivo** e ânodo no negativo. NC fica sem fio.

`esp32dev` é o alvo genérico de compilação. **ESP32-WROOM-32 identifica o módulo, não a posição dos pinos de um DevKit específico.** Confira a serigrafia de GPIO34, GPIO26, 3V3 e GND na placa real. O relé precisa aceitar alimentação VCC de 3,3 V, além de lógica de entrada de 3,3 V.

Não há sensor de temperatura neste circuito: a API fornece `temperature: null`. O firmware não inventa temperatura nem incrementos de umidade após irrigar.

## Organização

```text
include/config.h             Pinos, limites e opções de funcionamento
include/secrets.example.h    Modelo das configurações locais
include/secrets.h            Wi-Fi, token e vínculo da planta; ignorado pelo Git
src/main.cpp                 GPIO, Wi-Fi, API HTTP e tarefa de controle
lib/GardenSafety/            Política de controle C++ independente do hardware
test/host/                   Testes locais da política de controle
tools/test_host.py           Compila e executa os testes locais
platformio.ini              Ambiente Arduino/ESP32
API.md                      Protocolo HTTP e estados
INTEGRACAO_APP.md            Mapeamento para o app e integração pendente
```

## Configuração inicial

Copie `include/secrets.example.h` para `include/secrets.h`. Configure as macros seguindo o modelo e os locais de definição indicados em `config.h`:

| Macro | Uso |
|---|---|
| `MYGARDEN_WIFI_SSID` | Nome da rede Wi-Fi de 2,4 GHz |
| `MYGARDEN_WIFI_PASSWORD` | Senha da rede |
| `MYGARDEN_API_TOKEN` | Token aleatório local de 32 a 128 caracteres |
| `MYGARDEN_PLANT_ID` | ID exato do único cadastro associado a este circuito, de 1 a 64 caracteres |
| `MYGARDEN_RELAY_ACTIVE_LEVEL` | `-1` até confirmar; depois `0` para ativo em LOW ou `1` para ativo em HIGH |
| `MYGARDEN_PUMP_ENABLED` | `0` inicialmente; `1` apenas no comissionamento da bomba |
| `MYGARDEN_AUTOMATIC_ENABLED` | `0` inicialmente; liberação explícita de intenções automáticas do app |
| `MYGARDEN_AUTONOMOUS_ENABLED` | `1` habilita a rega decidida pelo ESP32, sem app aberto; manter `0` até concluir a montagem |
| `MYGARDEN_AUTONOMOUS_MINIMUM`, `MYGARDEN_AUTONOMOUS_TARGET` | Limites percentuais de início e parada, inicialmente 35/65; ajustar à planta e à calibração |
| `MYGARDEN_AUTONOMOUS_PULSE_MS` | Duração máxima de cada pulso autônomo, inicialmente 30000 ms |
| `MYGARDEN_WEB_ORIGIN` | Origem web exata autorizada, opcional; não usar `*` |

Não publique `secrets.h`, senha de Wi-Fi ou token. Não coloque token em URL ou parâmetros de consulta.

Com nível ativo `-1`, o GPIO do relé permanece como entrada e o firmware não habilita acionamentos. Isso **não garante o estado elétrico de um módulo conectado a uma entrada flutuante**. Faça a primeira configuração com a alimentação de 5 V da bomba desligada e confirme o comportamento durante inicialização, reset e gravação.

O ESP32 atua como estação Wi-Fi (STA); não cria ponto de acesso aberto. Todos os endpoints da aplicação exigem `Authorization: Bearer <token>`. HTTP destina-se somente à rede local de confiança: não há TLS nem proteção do token contra observação nessa rede. Não exponha essa porta na internet.

`WebServer` atende um cliente por vez. Clientes lentos ou corpos grandes podem atrasar a API, inclusive `/irrigation/stop`. O limite lógico de 1 KiB é verificado depois de receber o corpo e não protege previamente a alocação de memória do transporte. A tarefa local que verifica prazo e intertravamentos é independente do atendimento HTTP; isso não transforma o protótipo em serviço para rede pública.

## Compilar

O ambiente fixa `platformio/espressif32@8.0.0`, framework Arduino, placa `esp32dev` e `ArduinoJson@7.4.2` em `platformio.ini`. **Compilação da versão 0.2.2 confirmada em 27/11/2026** com Arduino-ESP32 3.3.12: PlatformIO `SUCCESS`, RAM estática de 52.276 bytes (16,0%) e programa de 1.014.929 bytes (77,4% da partição disponível). Os números não incluem o consumo dinâmico durante operação.

Com PlatformIO instalado, execute dentro de `firmware/`:

```bash
pio run
```

Neste workspace, as ferramentas podem estar instaladas localmente em `.tools/pio`, com os dados em `.pio-core`. No PowerShell, essa instalação pode ser usada sem instalação global:

```powershell
$env:PLATFORMIO_CORE_DIR = Join-Path (Get-Location) '.pio-core'
& '.\.tools\pio\Scripts\pio.exe' run
```

`.tools/`, `.pio-core/`, `.pio/` e segredos locais não devem entrar no Git.

## Atualizar para 0.4.0

1. Preserve o arquivo local `include/secrets.h` com a configuração já validada da placa, incluindo polaridade, habilitação da bomba e automação. Deixe a fonte da bomba desligada durante a gravação.
2. Conecte o ESP32 pelo USB. Na pasta `firmware`, execute `pio device list` para identificar a porta e `pio run -t upload --upload-port COMx`, substituindo `COMx` pela porta encontrada. Use a atualização normal, sem apagar a flash, para preservar a calibração.
3. Abra `pio device monitor -b 115200`. Confira a versão 0.4.0 e o IP. Abra o app atualizado na mesma rede e consulte **Configurações → Configurações de irrigação**.
4. Prepare reservatório, bomba submersa e saída de água antes de religar a fonte. Siga o [checklist de bancada](INTEGRACAO_APP.md#checklist-de-bancada).

## Testes locais confirmados

Dentro de `firmware/`, com Python e um compilador C++ (`g++` ou `clang++`):

```bash
python tools/test_host.py
```

Se o compilador não estiver no PATH ou nos locais reconhecidos pelo script, configure `MYGARDEN_CXX` com o caminho para seu executável. O script compila com C++11, `-Wall -Wextra -Werror -pedantic` e grava o executável em `build/host/`.

Resultado confirmado: **504 verificações da política C++11 passaram no computador**. São testes da calibração, estados, intertravamentos, prazos, limites, repetição de comandos e regra de rega autônoma, temporizador de avaliação e recuperação dos intervalos usando armazenamento em memória. Os testes locais não executam `src/main.cpp`, Wi-Fi, HTTP, NVS ou GPIO de um ESP32. A rega automática foi validada fisicamente uma vez; o modo manual com solo úmido ainda depende de teste pelo app atualizado.

## Ativar a rega autônoma

O relé HIGH, a calibração seca/úmida e a saída real de água foram confirmados em testes anteriores. Para operar sem computador, primeiro alimente o ESP32 pela sua entrada USB com um ramo da fonte de 5 V, além do ramo que já vai ao COM do relé. Faça a ligação com a fonte desligada e confira polaridade, corrente e repouso do relé antes de religar.

Depois de deixar a bomba submersa, a mangueira direcionada e o sensor no solo, ajuste `MYGARDEN_AUTONOMOUS_ENABLED=1` em `include/secrets.h` e grave o firmware. Ele exige calibração salva, leitura válida abaixo do mínimo configurado durante 30 segundos e relógio sincronizado antes do primeiro pulso. Atingir o alvo encerra o ciclo. Ao terminar um pulso pelo tempo, a placa espera o descanso configurado e pode retomar em uma avaliação seguinte se ainda estiver abaixo do alvo. Ao reiniciar, a placa preserva o descanso e exige nova confirmação de solo seco. Umidade acima do alvo, sensor inválido ou parada explícita interrompem o pulso. A perda do Wi-Fi durante um pulso autônomo não impede o limite local de duração. O app pode ativar ou desativar a automação por `POST /api/v1/autonomy`; a escolha fica salva no ESP32.

Os valores iniciais 35%/65% são demonstrativos e precisam corresponder à planta e ao solo reais. Sem relógio sincronizado após uma partida fria, ou se a gravação do último acionamento na memória falhar, a rega autônoma permanece bloqueada. `GET /api/v1/status` mostra `capabilities.autonomousIrrigation`; o app exibe e pode alterar esse estado.

## Controle e limites

- Bomba desabilitada inicialmente; nível ativo do relé não presumido.
- Comando manual exige armamento explícito por cinco minutos; o controle autônomo arma localmente apenas após cumprir as condições acima.
- Uma planta fixa; comandos de outra planta ou de `bootId` antigo são rejeitados.
- Pulso manual de 1–10 segundos inteiros; pulso automático de 100–30000 ms, sem funcionamento indefinido.
- Parada por tarefa independente do HTTP, com ciclo nominal de 10 ms.
- Parada em sensor inválido ou desatualizado por mais de três segundos, alvo ou fim do tempo. Comandos manuais também param em perda de rede; um pulso autônomo já iniciado termina pelo controle local.
- Espera manual configurável após cada ciclo (5–300 segundos, padrão 60); limite combinado de 120 segundos acumulados em janela móvel de uma hora. O descanso automático conta a partir do desligamento. Após reset, a reserva gravada antes do acionamento usa o fim mais tardio previsto para o pulso.
- Parada explícita desarma. O evento registra a duração observada pelo controle em milissegundos, que pode ser menor que o pedido por interrupção antecipada. O ciclo de 10 ms é nominal, não uma garantia de tempo real: agendamento ou falha do sistema pode atrasar a parada.
- `automatic` na API avalia uma intenção do cliente; com `MYGARDEN_AUTONOMOUS_ENABLED=1`, o ESP32 também decide iniciar pulsos sem o app aberto.

Não há sensor de fluxo, nível do reservatório ou realimentação do relé: o evento confirma o comando elétrico, não água entregue. Uma leitura analógica plausível não comprova sonda íntegra ou bem posicionada. Entrada flutuante, contato colado e falhas elétricas não são resolvidos por limites de software.

Calibração, intervalos, opção de automação e início da última rega ficam em NVS. A cada inicialização a bomba começa desligada e cumpre toda a espera manual salva. Reduções da espera durante um pulso ou descanso são recusadas. Eventos recentes, sequências, armamento e orçamento de uma hora ficam em RAM.

Veja [API.md](API.md) para autenticação, sequências, respostas e limitações de horário.

## Referências de implementação

- [Espressif — ADC no Arduino-ESP32](https://docs.espressif.com/projects/arduino-esp32/en/latest/api/adc.html): leitura bruta, resolução e leitura em milivolts.
- [Espressif — Preferences](https://docs.espressif.com/projects/arduino-esp32/en/latest/api/preferences.html): armazenamento da calibração em NVS.
- [PlatformIO — ESP32 Dev Module](https://docs.platformio.org/en/latest/boards/espressif32/esp32dev.html): alvo de compilação `esp32dev`.
