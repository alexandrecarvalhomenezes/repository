# O Meu Mecânico — especificação do produto

Documento vivo. Registra o que foi pedido, como o protótipo v2 resolve e o que falta para a versão real.

## Visão

Um histórico de manutenção do carro que pertence ao dono, é lançado pela oficina e confirmado pelo dono. As avaliações e as notas fiscais conferidas geram um ranking público de oficinas (modelo parecido com o iFood).

## Perfis

| Perfil | Entra com | Vê |
|---|---|---|
| Proprietário | Google ou e-mail e senha | Seus veículos, histórico completo (oficinas e valores), avisos, busca de oficinas |
| Oficina (empresa) | CNPJ e senha, depois de cadastro aprovado | Veículos vinculados, histórico deles sem nome nem valores de outras oficinas, pendências, perfil público |
| Equipe O Meu Mecânico | Acesso interno | Fila de notas fiscais para aprovar ou recusar, aprovação de cadastros de oficina |

## Regras de negócio

1. **Placa é a chave única do veículo.** Um veículo tem um só dono ativo. Se a placa já tiver dono, a transferência exige o CRLV.
2. **Um dono pode ter vários veículos** (vários cartões na garagem).
3. **Vínculo oficina–veículo só com aceite do dono.** A oficina digita a placa e o dono recebe um aviso dentro do app (Aceitar ou Recusar). Sem aceite, a oficina não vê histórico nem lança serviço. Se a placa não tem dono no app, fica como convite. Só empresas aprovadas pedem acesso e lançam serviços.
4. **O dono pode remover o acesso** de uma oficina a qualquer momento.
5. **Privacidade entre oficinas.** A oficina vê o que foi feito e as peças trocadas por outras oficinas, mas não vê o nome delas nem os valores.
6. **Fluxo de um serviço:**
   1. A oficina lança: tipo (mecânica, funilaria e pintura, vidros, elétrica, pneus e rodas, acessórios), km, problema identificado, o que foi feito, peças (com imagem), horas de mão de obra, valor da hora e valor das peças.
   2. O dono recebe um aviso, confere, confirma que foi feito e pago (ou contesta) e avalia na hora: atendimento, serviço prestado, proatividade e pontualidade (de 1 a 5).
   3. Dois dias depois, recebe um novo aviso: "o carro se manteve bem?" (de 1 a 5, com marcadores como "problema voltou").
   4. A oficina envia a foto da nota fiscal ou do cupom.
      Só a oficina, a equipe e quem era dono na data do serviço abrem a nota. Um dono posterior vê a foto do painel, mas não a nota.
   5. A equipe confere a nota (prestador, CNPJ, data, placa e valor). Se aprovada, o serviço ganha o selo **Verificado**. Sem nota, fica com a marca **Sem nota fiscal**.
7. **Estética automotiva** é uma categoria própria, para o dono e para a empresa:
   - O histórico do carro tem a aba Estética automotiva, ao lado de Mecânica, Funilaria e as outras.
   - A empresa marca "Estética automotiva" no cadastro e escolhe quais serviços oferece. Eles aparecem com emoji no perfil e na busca.
   - Serviços (22): 🚿 lavagem simples, 🧽 lavagem detalhada, 💧 lavagem a seco, ⚙️ limpeza do motor, 🧪 descontaminação, 🫧 enceramento, ✨ polimento técnico, 🪞 espelhamento, 💎 vitrificação, 🛡️ PPF, 🎨 envelopamento, 🕶️ insulfilm, 🪑 higienização interna, 🛋️ hidratação de couro, 🌬️ oxi-sanitização, ❄️ higienização do ar-condicionado, 🔦 restauração de faróis, 🌧️ cristalização de vidros, 🧴 revitalização de plásticos, 🛞 limpeza e proteção de rodas, 🔨 martelinho de ouro, 🐾 remoção de pelos de pet.
   - Ao lançar estética, a empresa marca os serviços feitos (em vez de peças), informa o tempo e o valor dos serviços.
8. **Proteção sobre valores lançados pela empresa:**
   - O dono só confirma depois de ver o valor detalhado (peças, serviços e mão de obra) e marcar "confirmo que paguei R$ X".
   - O dono vê o preço de referência de mercado das peças e dos serviços para comparar. Cada empresa define seu preço; a referência não acusa ninguém.
   - O dono pode contestar com motivo: não fez o serviço, valor diferente (informando quanto pagou), serviço incompleto ou km errada. A empresa e a equipe são avisadas e a avaliação fica suspensa.
   - A equipe recusa a nota fiscal se o valor dela for diferente do lançado. Sem nota aprovada, o serviço não ganha o selo Verificado.
   - Outras empresas nunca veem os valores.
9. **Quilometragem obrigatória e sem redução** (contra a adulteração do hodômetro):
   - **Só o km registrado pela empresa que faz um serviço pode ser verificado.** O dono também pode adicionar o km (no cadastro do carro ou depois), para manter os lembretes em dia. Esse registro leva o selo "Adicionado pelo proprietário" e nunca conta como verificado.
   - **Nenhum registro de km é apagado.** O km do dono não pode ser menor que o atual, e o app avisa isso antes de salvar. Se o dono digitou errado, ele envia uma justificativa. Só a equipe pode anular o registro, que continua visível para o dono como "Anulado pela equipe". Até a resposta, o registro continua valendo.
   - Quando uma empresa registra um km menor que o último registro, dela, de outra empresa ou do dono, ela precisa justificar. O km do carro não diminui sozinho. Um km que o dono informou depois da data do serviço não exige justificativa.
   - Todo serviço exige a quilometragem do painel, exceto os de estética automotiva (lavagem, polimento etc.), em que é opcional. Se a empresa de estética informar o km, valem as mesmas regras; se não informar, o serviço aparece "sem km" e não entra no histórico de quilometragem. A empresa vê o último registro do carro antes de lançar.
   - **Foto do painel (opcional):** com foto, o registro aparece como "Km com foto" (verificado). Sem foto, aparece em vermelho, "Km sem foto, não verificado", para o dono, no histórico e para a equipe.
   - **Como garantir que a foto é real e não feita por IA** (camadas, nenhuma sozinha resolve):
     1. A foto só pode ser tirada pela câmera dentro do app, na hora. A galeria fica bloqueada, então não dá para subir uma imagem pronta.
     2. O app grava data, hora e GPS no momento da captura. Hora fora do serviço ou local longe do endereço da empresa marca a foto para revisão.
     3. Cada foto tem uma impressão digital (hash). A mesma foto não pode ser usada duas vezes, nem em outro carro.
     4. Leitura automática (OCR) do número na foto, comparada com o km digitado.
     5. Serviço de detecção de imagem gerada ou editada por IA (custa frações de centavo por foto). Também vale ler as credenciais de conteúdo (padrão C2PA) que alguns celulares já gravam.
     6. Uma segunda foto, na mesma sessão, com a placa ou o chassi visível, prova que o painel é daquele carro.
     7. A equipe confere por amostragem e sempre que algo for marcado. Empresa pega fraudando perde o selo e pode ser suspensa.
   - A quilometragem nunca pode diminuir.
   - A oficina só pode lançar um valor menor que o último registro com justificativa (por exemplo, painel trocado). O serviço fica marcado "Km abaixo do anterior" e o dono é avisado.
   - Cada serviço confirmado atualiza a quilometragem do carro.
   - A ficha técnica mostra o histórico de quilometragem com o selo "Quilometragem consistente" ou o alerta com a data da redução. A oficina vinculada vê o mesmo histórico, sem nomes de outras oficinas. Isso dá valor ao histórico na hora de vender o carro.
   - No banco, um gatilho (`odometer_guard`) rejeita leituras menores; a regra não depende só da tela.
10. **Ranking de oficinas:** a média bayesiana da nota de entrega e da nota de 2 dias depois (oficinas com poucas avaliações puxam para 4,2), mais um bônus pela porcentagem de notas fiscais verificadas e por responder às avaliações. As melhores aparecem no topo da busca.
11. **Cadastro da oficina:** razão social, nome fantasia, CNPJ, inscrição estadual (opcional), telefone ou WhatsApp, e-mail, endereço completo, especialidades, no mínimo 3 fotos (fachada e espaço) e um vídeo de até 60 s. Os links do Google Maps e do Waze são gerados a partir do endereço. O perfil só aparece nas buscas depois que a equipe confere o CNPJ.
    - **Marcas e tipos de veículo que atende (obrigatório):** carros, motos, caminhões, vans, ônibus ou outros, e "Todas as marcas" ou só as marcas escolhidas em um quadro com logos. A busca do dono mostra só as empresas que atendem a marca e o tipo do veículo dele; um botão mostra as outras. As marcas aparecem com a logo na lista e no perfil. As logos pertencem às marcas e não indicam concessionária nem serviço autorizado; o perfil avisa isso.

12. **Mensagens, agendamento, agenda e CRM:**
   - **Mensagens:** chat interno entre o dono e a empresa, como um WhatsApp dentro do app. Uma conversa por dono e empresa. O dono abre a conversa pelo perfil da empresa (botão "Mensagem"). O telefone de ninguém aparece; o dono só compartilha se quiser. O perfil mostra "Costuma responder em…", calculado pelo tempo médio de resposta, e isso entra no ranking como bônus.
   - **Agendamento pelo dono:** escolhe o carro, o serviço, o dia e um horário livre. Os horários ocupados aparecem cinza, sem dizer de quem são. O pedido chega como "Aguardando confirmação"; a empresa confirma, troca o horário ou recusa, e o dono recebe o aviso. O dono só pode cancelar o próprio pedido.
   - **Agenda da empresa:** visão por ano (quantidade de agendamentos por mês), por mês (calendário com número por dia; laranja quando há pedido aguardando) e por dia (horários das 8h às 17h em colunas por mecânico). A empresa cadastra os mecânicos, atribui cada serviço a um deles e pode lançar agendamentos de clientes que chegaram por telefone ou no balcão. O banco impede o mesmo mecânico em dois serviços no mesmo horário.
   - **CRM simples:** quem manda mensagem ou agenda vira automaticamente um contato da empresa, com etapa (Novo lead, Em conversa, Agendado, Cliente) que avança sozinha, etiquetas livres (por exemplo, VIP, Frota, Troca de óleo), notas, veículos, agendamentos e serviços. Filtros por etapa, etiqueta, nome e placa. Etiquetas e notas são privadas da empresa; o dono nunca vê.
   - **LGPD:** o lead só existe porque o dono iniciou o contato. A empresa não exporta a lista nem envia mensagens em massa pelo app. Lembretes de retorno e promoções só vão para quem deu opt-in àquela empresa (regra 15).

13. **Dono do carro: o que vem a mais**
   - **Serviços antigos declarados:** o dono lança o que fez antes de usar o app (oficina, data, o que foi feito, foto do recibo opcional). Aparecem com o selo "Declarado pelo dono", sem km e sem selo de verificação, e nunca contam para a quilometragem.
   - **Orçamento item por item:** a oficina manda o orçamento com cada peça e mão de obra, marcadas como necessárias ou recomendadas, com foto da peça gasta. O dono aprova ou recusa cada item; o total se ajusta. Um orçamento aprovado vira serviço com um toque.
   - **Escolhas do cliente:** ao criar a conta, o dono responde a duas perguntas, sem resposta marcada: receber o orçamento no app antes do serviço ou aprovar pessoalmente; acompanhar cada etapa ou receber só o aviso de carro pronto. Ele muda quando quiser em Perfil, Notificações. A oficina vê a escolha no agendamento e no carro. Quem aprova pessoalmente não recebe orçamento pelo app, e a oficina só registra o serviço. A confirmação do serviço registrado continua igual para todos. Contas sem resposta funcionam como "sim" até a pessoa escolher.
   - **Pedir orçamento a até 3 oficinas:** o dono descreve o problema, escolhe até 3 oficinas e compara as respostas lado a lado (total, prazo, nota).
   - **Lembretes:** troca de óleo e revisão (estimadas pelo km médio e pelo uso do carro: particular, aplicativo ou frota), pneus, garantia de 90 dias do último serviço (CDC), licenciamento, IPVA pelo final da placa e recall. Cada lembrete tem "Agendar" ou "Achar oficina".
   - **WhatsApp:** com opt-in, os avisos (orçamento, carro pronto, confirmação de presença) também chegam por WhatsApp.
   - **Status do carro na oficina:** recebido, em diagnóstico, aguardando aprovação, aguardando peça, em execução, pronto, entregue. O dono acompanha em tempo real e confirma o checklist de entrada (avarias, combustível, objetos, fotos).
   - **Garantia de 90 dias:** cada serviço mostra até quando vale a garantia legal e abre a conversa com a oficina.
   - **Relatório para venda e transferência:** link ou QR com o histórico e o selo de km, sem dados pessoais e, por padrão, sem valores. Na venda, o dono transfere o carro para o comprador; o histórico segue a placa. A transferência gera um código, enviado no link do WhatsApp: só quem tem o código (ou entra com o email confirmado indicado) aceita o carro. Digitar o celular do comprador no perfil não dá acesso.
   - **Motos e motoristas de aplicativo:** motos têm cadastro e ícone próprios; o uso "aplicativo" encurta os intervalos dos lembretes.

14. **Empresa: o que vem a mais**
   - **Convite pelo WhatsApp:** ao lançar uma placa sem dono no app, a oficina manda um convite pronto pelo WhatsApp; o dono entra e já encontra o serviço. O link leva um código de uso único; depois de receber o carro, o dono ainda precisa aceitar a oficina. Adesivo de troca de óleo com QR code para colar no carro.
   - **Ponto no mapa:** no cadastro, o endereço vira um ponto no mapa (busca do OpenStreetMap) e a empresa ajusta até a porta. Se a busca só acha a rua, ou se o GPS está impreciso, a empresa precisa confirmar o ponto. Sem ponto a equipe não aprova. Depois de aprovada, mudar o endereço ou mover o ponto 200 m ou mais abre uma pendência para a equipe, que aceita ou volta ao local anterior.
   - **Orçamento digital** (regra 13) e **ordem de serviço** com checklist de entrada (fotos de 4 lados, avarias, combustível, objetos) e status que o dono acompanha.
   - **Kits prontos** (óleo + filtros, pastilhas, alinhamento e balanceamento, higienização…) e "Repetir último serviço" para lançar em segundos.
   - **Lembretes de retorno:** lista de clientes com óleo ou revisão vencendo; envio um a um ou automático, só para quem deu opt-in.
   - **Promoções por etiqueta do CRM:** no máximo uma por semana, só para quem aceitou ofertas daquela empresa.
   - **Menos faltas:** confirmação automática no dia anterior e sinal opcional por Pix (valor definido pela empresa, abatido no serviço).
   - **Painel de resultados:** faturamento, ticket médio, serviços, nota, clientes que voltaram, funil (contatos, agendaram, atendidos) e de onde vieram os clientes (app, balcão, telefone).
   - **Modo apresentação:** demonstração com dados de exemplo para mostrar o app porta a porta.

15. **Planos da empresa (preços a definir):**
   - **Grátis:** perfil, ranking, chat, agenda com um mecânico, lançar serviços, convite e adesivo.
   - **Pro:** orçamento digital, ordem de serviço com checklist, lembretes de retorno, promoções, painel de resultados, confirmação e sinal por Pix, CRM completo.
   - **Plus:** tudo do Pro, mais vários mecânicos, agenda por mecânico e login do mecânico (ele vê a própria agenda e muda o status, nunca vê valores).
   - **Parceiro fundador:** as primeiras empresas da cidade ganham condição especial e o selo.
   - Sem comissão por serviço. O dono do carro nunca paga.

16. **Respostas às objeções da empresa (venda porta a porta):**
   - "Vou ficar exposto": a oficina honesta ganha destaque. Ninguém vê os valores de outra oficina, e a empresa responde publicamente às avaliações.
   - "Nota fiscal me complica": a nota é um selo opcional que vende mais, não uma punição. Quem anexa sobe no ranking; quem não anexa não perde nada.
   - "Não tenho tempo": kits, repetir último serviço e (fase 2) ditado por áudio. Lançar um serviço leva menos de um minuto.
   - "Meu cliente não usa app": o convite vai pelo WhatsApp e o histórico já está lá quando ele entra.
   - "Quanto custa": começa grátis, sem comissão.

## Área da equipe

A equipe entra pelo mesmo app, com uma conta separada (sem carro e sem empresa). Só a administração coloca e tira pessoas da equipe.

- **Pendências:** uma fila única, da mais antiga para a mais nova, com atendimento, contestações, correções de km, km menor que a anterior, notas fiscais, empresas novas, seguros, comprovantes, pedidos de plano e indicações.
- **Buscar:** acha carro, pessoa ou empresa por placa, nome, e-mail, telefone ou CNPJ.
- **Fichas:** carro (azul), pessoa (verde), empresa (laranja) e serviço (preto). Cada uma mostra o identificador que não se repete: placa, e-mail, CNPJ ou número do serviço. O alvo aparece de novo na janela de cada alteração.
- **Alterações:** a equipe corrige dados, muda dono e placa, anula km e serviço, remove avaliação e foto, muda plano e situação da empresa, bloqueia e exclui conta. Quase todas pedem motivo, e a pessoa afetada recebe um aviso.
- **Registro:** toda alteração fica gravada com quem fez, quando, o motivo e o antes e depois. Nem a equipe apaga o registro.
- **Limites:** a equipe não apaga arquivos de serviço (nota fiscal e foto do painel) e não vê as conversas entre dono e oficina.

## Imagem do carro

Os modelos mais comuns têm imagem por modelo e geração, em um padrão só: carro de lado, virado para a direita, fundo limpo, sem emblema da marca e sem placa; nunca de frente. São imagens de estúdio feitas para o aplicativo ou fotos de licença livre, estas com o nome do autor. Nunca se copia foto do Google, de montadora ou de outro aplicativo. A picape de cabine dupla não recebe a imagem da simples, nem o contrário. Os outros mostram um desenho pelo formato e pela cor. A equipe troca as fotos em Mais, Imagens dos modelos. As placas dos carros fotografados são apagadas. O cartão do veículo traz a foto à esquerda e, à direita, o modelo e a placa; a seta abre os outros veículos.

## De onde vêm os dados

| Dado | Fonte sugerida | Custo | Observação |
|---|---|---|---|
| Marca, modelo, ano e versão | Tabela FIPE (API pública da FIPE ou o espelho gratuito parallelum.com.br/fipe) | Grátis | Serve para o cadastro manual com listas de seleção |
| Dados pela placa (marca, modelo, ano, cor, motor e potência) | APIs pagas de consulta veicular (há vários fornecedores no Brasil) | De centavos a cerca de R$ 1 por consulta | Escolher o fornecedor por preço e cobertura. Cachear cada placa para não pagar duas vezes |
| Ficha do motor (cilindrada, potência, câmbio) | O fornecedor da placa ou a versão da FIPE | Incluso ou grátis | A FIPE traz isso no nome da versão |
| Manual do proprietário | Portais oficiais das montadoras (a maioria publica os PDFs de graça) | Grátis para abrir o link | Hospedar uma cópia dentro do app exige autorização da montadora (direitos autorais). Fase 1: link para o PDF oficial por modelo e ano. Fase 2: parcerias para exibir dentro do app |
| Catálogo de peças com imagens | Catálogos de autopeças (por exemplo, TecDoc) ou base própria | Pago (licença) ou trabalho interno | Fase 1: catálogo próprio com cerca de 200 peças genéricas e ícones. Fase 2: catálogo por aplicação (peça certa para cada carro) |
| Transcrição de áudio da oficina | API de voz para texto mais IA para preencher os campos | Cerca de R$ 0,03 a 0,10 por minuto | Deixar para depois, como combinado. O protótipo já mostra onde entra |

## Banco de dados

Supabase (plano gratuito para o teste). Esquema em [`supabase/schema.sql`](../supabase/schema.sql), com Row Level Security garantindo as regras 3, 5, 12, 13, 14 e 15 no próprio banco: o CRM é visível só para a empresa; o dono só pede e cancela horários, confirma presença e aprova itens do orçamento sem mudar valores; um pedido de orçamento vai a no máximo 3 oficinas; orçamento, retornos e promoções exigem o plano Pro; mais de um mecânico exige o Plus; o mecânico só muda o status da OS e lê a agenda por uma visão sem valores.

Limites do plano gratuito (confirmar no site do Supabase): banco de 500 MB e 1 GB de armazenamento de arquivos. Fotos, vídeos e notas fiscais vão para o Storage, então os vídeos das oficinas devem ser comprimidos ou hospedados à parte quando o número de oficinas crescer.

## Próximos passos

1. Avaliar o protótipo v2 e ajustar o visual e os fluxos.
2. Criar o projeto no Supabase e aplicar o `schema.sql`.
3. Construir o app real (PWA em Next.js ou React e Supabase) reaproveitando as telas do protótipo.
4. Contratar a API de placa e importar a FIPE.
5. Fase 2: manual dentro do app, catálogo por aplicação e ditado por áudio.
