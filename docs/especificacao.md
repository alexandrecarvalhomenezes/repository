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
3. **Vínculo oficina–veículo só com aceite do dono.** A oficina digita a placa e o dono recebe um aviso dentro do app (Aceitar ou Recusar). Sem aceite, a oficina não vê histórico nem lança serviço. Se a placa não tem dono no app, fica como convite.
4. **O dono pode remover o acesso** de uma oficina a qualquer momento.
5. **Privacidade entre oficinas.** A oficina vê o que foi feito e as peças trocadas por outras oficinas, mas não vê o nome delas nem os valores.
6. **Fluxo de um serviço:**
   1. A oficina lança: tipo (mecânica, funilaria e pintura, vidros, elétrica, pneus e rodas, acessórios), km, problema identificado, o que foi feito, peças (com imagem), horas de mão de obra, valor da hora e valor das peças.
   2. O dono recebe um aviso, confere, confirma que foi feito e pago (ou contesta) e avalia na hora: atendimento, serviço prestado, proatividade e pontualidade (de 1 a 5).
   3. Dois dias depois, recebe um novo aviso: "o carro se manteve bem?" (de 1 a 5, com marcadores como "problema voltou").
   4. A oficina envia a foto da nota fiscal ou do cupom.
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
   - **Só a empresa que faz um serviço registra a quilometragem. O dono nunca altera o km**, nem no cadastro do carro: o km entra no primeiro serviço.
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
   - A oficina só pode lançar um valor menor com justificativa (por exemplo, painel trocado). O serviço fica marcado "Km abaixo do anterior" e o dono é avisado.
   - Cada serviço confirmado atualiza a quilometragem do carro. O dono nunca altera a quilometragem; só uma empresa que presta serviço lança o km.
   - A ficha técnica mostra o histórico de quilometragem com o selo "Quilometragem consistente" ou o alerta com a data da redução. A oficina vinculada vê o mesmo histórico, sem nomes de outras oficinas. Isso dá valor ao histórico na hora de vender o carro.
   - No banco, um gatilho (`odometer_guard`) rejeita leituras menores; a regra não depende só da tela.
10. **Ranking de oficinas:** a média bayesiana da nota de entrega e da nota de 2 dias depois (oficinas com poucas avaliações puxam para 4,2), mais um bônus pela porcentagem de notas fiscais verificadas e por responder às avaliações. As melhores aparecem no topo da busca.
11. **Cadastro da oficina:** razão social, nome fantasia, CNPJ, inscrição estadual (opcional), telefone ou WhatsApp, e-mail, endereço completo, especialidades, no mínimo 3 fotos (fachada e espaço) e um vídeo de até 60 s. Os links do Google Maps e do Waze são gerados a partir do endereço. O perfil só aparece nas buscas depois que a equipe confere o CNPJ.

12. **Mensagens, agendamento, agenda e CRM:**
   - **Mensagens:** chat interno entre o dono e a empresa, como um WhatsApp dentro do app. Uma conversa por dono e empresa. O dono abre a conversa pelo perfil da empresa (botão "Mensagem"). O telefone de ninguém aparece; o dono só compartilha se quiser. O perfil mostra "Costuma responder em…", calculado pelo tempo médio de resposta, e isso entra no ranking como bônus.
   - **Agendamento pelo dono:** escolhe o carro, o serviço, o dia e um horário livre. Os horários ocupados aparecem cinza, sem dizer de quem são. O pedido chega como "Aguardando confirmação"; a empresa confirma, troca o horário ou recusa, e o dono recebe o aviso. O dono só pode cancelar o próprio pedido.
   - **Agenda da empresa:** visão por ano (quantidade de agendamentos por mês), por mês (calendário com número por dia; laranja quando há pedido aguardando) e por dia (horários das 8h às 17h em colunas por mecânico). A empresa cadastra os mecânicos, atribui cada serviço a um deles e pode lançar agendamentos de clientes que chegaram por telefone ou no balcão. O banco impede o mesmo mecânico em dois serviços no mesmo horário.
   - **CRM simples:** quem manda mensagem ou agenda vira automaticamente um contato da empresa, com etapa (Novo lead, Em conversa, Agendado, Cliente) que avança sozinha, etiquetas livres (por exemplo, VIP, Frota, Troca de óleo), notas, veículos, agendamentos e serviços. Filtros por etapa, etiqueta, nome e placa. Etiquetas e notas são privadas da empresa; o dono nunca vê.
   - **LGPD:** o lead só existe porque o dono iniciou o contato. A empresa não exporta a lista nem envia mensagens em massa pelo app; mensagens de retorno (por exemplo, "sua revisão está chegando") ficam para uma fase com opt-in do dono.
   - **Modelo de negócio:** agenda com vários mecânicos e o CRM são bons candidatos a plano pago da empresa; o chat e o agendamento ficam grátis para o dono.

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

Supabase (plano gratuito para o teste). Esquema em [`supabase/schema.sql`](../supabase/schema.sql), com Row Level Security garantindo as regras 3, 5 e 12 no próprio banco (o CRM é visível só para a empresa; o dono só pede e cancela horários).

Limites do plano gratuito (confirmar no site do Supabase): banco de 500 MB e 1 GB de armazenamento de arquivos. Fotos, vídeos e notas fiscais vão para o Storage, então os vídeos das oficinas devem ser comprimidos ou hospedados à parte quando o número de oficinas crescer.

## Próximos passos

1. Avaliar o protótipo v2 e ajustar o visual e os fluxos.
2. Criar o projeto no Supabase e aplicar o `schema.sql`.
3. Construir o app real (PWA em Next.js ou React e Supabase) reaproveitando as telas do protótipo.
4. Contratar a API de placa e importar a FIPE.
5. Fase 2: manual dentro do app, catálogo por aplicação e ditado por áudio.
