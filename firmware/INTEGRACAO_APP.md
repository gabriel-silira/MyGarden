# Integração do ESP32 com o app

O MyGarden 1.0.0 usa a API HTTP local do firmware 0.2.2. Em 27/11/2026, o APK Android 0.2.1 foi instalado por cima do anterior, a hortelã foi vinculada ao ESP32 e o usuário confirmou a leitura real em Monitoramento. A rega automática do firmware enviou água e parou ao atingir o alvo. O controle manual com solo úmido ainda precisa de um teste pela tela do app atualizado.

## Vincular

No celular, abra **Configurações → Sensores e dispositivos**. Informe o IP exibido no monitor do ESP32, copie somente o valor de `MYGARDEN_API_TOKEN` de `firmware/include/secrets.h` e selecione a planta cujo ID corresponde a `MYGARDEN_PLANT_ID`. O app valida `plantId` e `deviceId` na resposta antes de guardar o vínculo. Neste protótipo, o IP de bancada é `192.168.1.7` e a planta física é `mint` (Hortelã); o IP pode mudar.

O token fica nas preferências locais do Android, sem criptografia adicional no app. HTTP também não tem TLS. Use uma rede Wi-Fi local de confiança, sem abrir a porta do ESP32 à internet. Não publique `secrets.h`, token ou senha da rede.

## Funcionamento

- A planta vinculada mostra umidade, estado da bomba e rega automática do ESP32. Outras plantas continuam no simulador, identificadas pela origem.
- O app consulta o ESP32 a cada cinco segundos enquanto está aberto. Leituras válidas com horário confiável entram no histórico local; os dados antigos de simulação são preservados e rotulados.
- Em **Irrigação**, **Regar por até 5 s** arma o ESP32 e envia um comando manual com nova sequência para o `bootId` atual. O modo manual aceita solo úmido, mas mantém sensor válido, intervalo de 60 segundos e orçamento de 120 segundos por hora.
- **Parar bomba** interrompe o pulso atual. **Rega automática** ativa ou pausa a decisão local do ESP32, salvando a escolha nele. Parar um pulso não desativa a automação.
- O firmware inicia sozinho a rega automática após 30 segundos abaixo de 35%, até 30 segundos por pulso, com alvo de 65% e descanso mínimo de 15 minutos salvo após reinício. O app não precisa ficar aberto nem manda um segundo pulso ao atualizar a leitura.
- Quando uma resposta de acionamento se perde, o app não repete o POST automaticamente. Mostra resultado não confirmado e consulta o estado. Um evento só entra no histórico se o firmware informar conclusão e horário utilizável.

## Limites atuais

O ESP32 não mede fluxo de água, nível do reservatório, temperatura ou estado elétrico dos contatos do relé. A API informa o comando dado à bomba, não o volume efetivamente entregue. O firmware conserva apenas os oito comandos recentes em RAM; com o app fechado, eventos antigos podem deixar de ser importados. O histórico já salvo no celular continua preservado.

O ESP32 ainda recebe energia pelo USB do computador na montagem atual. Para funcionar sozinho, falta derivar a fonte de 5 V para a entrada USB do DevKit, além do caminho da bomba pelo relé, depois de conferir a saída e a polaridade da fonte. A versão web da integração não foi validada com CORS e HTTP local; o teste confirmado foi no Android.

Atualizações do APK devem usar instalação por cima (`adb install -r`). Não desinstale o app nem use testes de integração que o desinstalem, pois isso pode apagar o histórico local.
