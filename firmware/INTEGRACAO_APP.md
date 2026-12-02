# Integração do ESP32 com o app

O controle configurável usa a API HTTP local do firmware 0.4.0 e do app 1.1.0. Em 27/11/2026, o APK Android 0.2.1 foi instalado por cima do anterior, a hortelã foi vinculada ao ESP32 e o usuário confirmou a leitura real em Monitoramento. A rega automática do firmware enviou água e parou ao atingir o alvo. O controle manual com solo úmido ainda precisa de um teste pela tela do app atualizado.

## Vincular

No celular, abra **Configurações → Sensores e dispositivos**. Informe o IP exibido no monitor do ESP32, copie somente o valor de `MYGARDEN_API_TOKEN` de `firmware/include/secrets.h` e selecione a planta cujo ID corresponde a `MYGARDEN_PLANT_ID`. O app valida `plantId` e `deviceId` na resposta antes de guardar o vínculo. Neste protótipo, o IP de bancada é `192.168.1.7` e a planta física é `mint` (Hortelã); o IP pode mudar.

O token fica nas preferências locais do Android, sem criptografia adicional no app. HTTP também não tem TLS. Use uma rede Wi-Fi local de confiança, sem abrir a porta do ESP32 à internet. Não publique `secrets.h`, token ou senha da rede.

## Funcionamento

- A planta vinculada mostra umidade, estado da bomba e rega automática do ESP32. Outras plantas continuam no simulador, identificadas pela origem.
- **Irrigação** permite escolher 1 a 10 segundos, em passos de 1 segundo. O app lembra a seleção ao soltar a barra. O valor inicial é 5 segundos. Somente confirmar **Regar** envia a duração no comando manual. Firmware anterior continua limitado à duração anunciada pela placa.
- A interface consulta o estado em repouso a cada 5 segundos. Durante pulso ou espera manual, consulta a cada 500 ms após a resposta anterior. A barra de progresso, o tempo restante e a disponibilidade vêm do estado do ESP32. **Parar irrigação** interrompe o pulso e desarma a bomba. A automação continua com a escolha previamente salva.
- **Configurações → Configurações de irrigação** aceita horas e minutos para a avaliação automática (1 minuto a 24 horas) e passos de 5 segundos para a espera manual (5 segundos a 5 minutos). **Salvar configurações** aguarda a confirmação da placa. O app conserva a seleção local da barra. O ESP32 grava a última duração manual solicitada quando ela muda em um comando válido. Um app sem seleção local usa esse valor ao conectar.
- O padrão de avaliação é 1 minuto, derivado da espera entre tentativas do firmware anterior. A placa continua amostrando a cada 500 ms e exigindo 30 segundos de solo seco, relógio válido e descanso configurável desde o desligamento da bomba (padrão de 15 minutos). Com os valores de fábrica, o limite é 35%, o alvo é 65% e o pulso automático dura até 30 segundos. A execução independe do app. Ao esgotar o pulso abaixo do alvo, o ciclo pode retomar depois do descanso na próxima avaliação. Ao atingir o alvo, parar manualmente, perder a validade da leitura ou reiniciar a placa, uma nova rega volta a exigir solo abaixo do mínimo por 30 segundos.
- A espera manual padrão é 60 segundos após o desligamento. Reiniciar a placa reinicia a espera completa. Para reduzi-la, aguarde o fim do pulso e da espera em curso. Um pulso manual aceita solo úmido e continua sujeito ao sensor e ao orçamento combinado de 120 segundos por hora.
- Quando uma resposta de acionamento se perde, o app não repete o POST automaticamente. Mostra resultado não confirmado e consulta o estado. Um evento só entra no histórico se o firmware informar conclusão e horário utilizável.

## Limites atuais

O ESP32 não mede fluxo de água, nível do reservatório, temperatura ou estado elétrico dos contatos do relé. A API informa o comando dado à bomba, não o volume efetivamente entregue. O firmware conserva apenas os oito comandos recentes em RAM; com o app fechado, eventos antigos podem deixar de ser importados. O histórico já salvo no celular continua preservado.

O ESP32 ainda recebe energia pelo USB do computador na montagem atual. Para funcionar sozinho, falta derivar a fonte de 5 V para a entrada USB do DevKit, além do caminho da bomba pelo relé, depois de conferir a saída e a polaridade da fonte. A versão web da integração não foi validada com CORS e HTTP local; o teste confirmado foi no Android.

Atualizações do APK devem usar instalação por cima (`adb install -r`). Não desinstale o app nem use testes de integração que o desinstalem, pois isso pode apagar o histórico local.

## Verificação da versão 0.3.0

O firmware compilou para `esp32dev` e passou em 488 verificações C++ no computador. A recuperação dos intervalos e as falhas de gravação foram exercitadas com armazenamento em memória. O Flutter passou na análise estática e em 51 testes. Os cinco testes do controle de irrigação também passaram no Edge com respostas HTTP simuladas, incluindo telas de 360 e 1280 pixels. O servidor de testes no Windows devolveu 404 para o CanvasKit. O navegador de teste recebeu o JavaScript e o WebAssembly locais do pacote web. O APK debug e o pacote web compilaram. A validação com a placa e a bomba desta versão segue no checklist abaixo.

## Checklist de bancada

Usar a mesma rede e a placa atualizada. Os itens abaixo exigem observação física nesta versão.

- [ ] Com a fonte da bomba desligada, conferir o repouso na inicialização, a versão e a recuperação dos intervalos após reiniciar.
- [ ] Preparar a saída de água e a bomba submersa. Mover o slider de 1 a 10 e confirmar que apenas o botão aciona o relé. Fechar e reabrir o app para conferir a seleção.
- [ ] Acionar separadamente 1, 5 e 10 segundos, respeitando a espera. Observar a água, o desligamento, o estado e a contagem na tela.
- [ ] Interromper um pulso de 10 segundos. Conferir parada, progresso, início da espera e bloqueio de um segundo comando, inclusive em outro cliente.
- [ ] Tentar reduzir a espera durante o descanso e reiniciar a placa. Confirmar que a nova rega só fica disponível após a espera confirmada.
- [ ] Salvar novos limites, pulso e descanso. Reabrir o app e reiniciar o ESP32 para conferir os valores. Confirmar parada pelo alvo, término pelo tempo e retomada após descanso apenas se o ciclo ainda estiver ativo.
- [ ] Salvar intervalos em minutos e horas, reconectar e comparar os dois valores. Fechar o app e verificar que o solo úmido permanece sem rega na avaliação. Em condição seca observar o alvo, a duração máxima e o descanso automático.
- [ ] Perder a conexão durante pulso manual e reconectar. Observar o intertravamento local, o estado recuperado e a ausência de repetição do comando.
- [ ] No Android e no navegador da LAN, conferir slider, confirmação, progresso e parada. Para web, usar uma origem HTTP autorizada em `MYGARDEN_WEB_ORIGIN` e respeitar as permissões de rede local do navegador.
