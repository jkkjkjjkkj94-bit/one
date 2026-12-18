# ONE — créditos internos
Sistema de atividades demonstrativas e pontos internos sem valor monetário. Não há criptomoeda negociável, anúncios reais, compras, vendas, transferências ou pagamentos.

## Acesso e identificadores
O cadastro por e-mail e senha é gerenciado pelo Supabase Auth; a confirmação de e-mail depende da configuração do provedor. O aplicativo não solicita CPF e não armazena a senha. O e-mail é normalizado e o Supabase impede repetição da mesma identidade de acesso por e-mail. Isso não comprova que cadastros com e-mails diferentes são da mesma pessoa.

O banco atribui automaticamente agência 001, servidor 2225 e número sequencial com no mínimo quatro dígitos (ex.: 001 · 2225 · 0001). A representação é única por banco, não é conta bancária. O código de servidor deve ser exclusivo entre bancos. Não existe roteamento multibanco nesta versão.

## Atividades e segurança
- Novas atividades demonstrativas publicadas por administrador autenticado ficam disponíveis no catálogo compartilhado da ONE.
- Novas conclusões usam validação no servidor, espera mínima, limite diário, limitação de frequência e unicidade por conta/atividade. Nenhuma resposta da pesquisa é armazenada.
- O servidor determina os pontos, sem aceitar valores de recompensa do navegador. Não há coleta de respostas reais nem anúncios externos.
- Registros históricos da versão anterior são preservados localmente e marcados como registros anteriores. Não são importados como conclusões verificadas; por isso não há deduplicação retroativa entre aparelhos.
- As permissões administrativas são atribuídas exclusivamente no banco. A área administrativa lista apenas códigos internos, papel e situação de acesso, não e-mails ou outras credenciais; não permite atribuir administradores.
- Avisos privados do administrador e avisos de novas atividades são consultados no login e durante o uso. É possível marcar avisos como lidos. A lista mostra os 100 avisos mais recentes acessíveis à conta. Mensagens privadas da administração também podem gerar um aviso Web Push genérico, sem conteúdo privado na tela bloqueada; avisos de atividades permanecem no aplicativo.
- Os testes transacionais verificaram a restrição de acessos, a unicidade, a validação temporal e as notificações sem manter dados de teste. As proteções básicas não substituem CAPTCHA, confirmação real de e-mail ou monitoramento de abuso.

## Implantação
GitHub Pages: https://jkkjkjjkkj94-bit.github.io/one/
ONE Business: https://jkkjkjjkkj94-bit.github.io/one/business.html — área demonstrativa independente, com rascunhos locais e sem cobrança.

No Supabase Auth, configure Site URL e Redirect URLs para https://jkkjkjjkkj94-bit.github.io/one/. Para uso público, recomenda-se confirmar e-mails, habilitar proteção contra senhas vazadas e configurar envio de e-mails e proteção de cadastro. A entrega real de e-mails não foi testada.

## Banco de dados
Para referência, schema-demo.sql contém o catálogo/configurações, schema-accounts.sql contém a atribuição de identificadores, e schema-demo-server.sql contém as migrações do catálogo compartilhado, conclusões e avisos. Já aplicadas ao projeto ONE; não reaplique ao mesmo banco.

## Notificações no celular
Em Perfil → Notificações, escolha Ativar neste aparelho e conceda a permissão. No iPhone/iPad 16.4 ou posterior, adicione o site à Tela de Início, abra o aplicativo instalado e ative as notificações. Em navegadores Android compatíveis, a instalação é opcional. O recurso foi reativado; os aparelhos devem optar por ativá-lo novamente. A permissão é voluntária, com até cinco aparelhos por conta; sair da conta desativa a inscrição do aparelho. O aviso não contém texto da mensagem ou identificadores pessoais. A central autenticada é a fonte do conteúdo. O sistema operacional ou o navegador pode limitar a entrega.

`one-sw.js` não armazena páginas ou sessões. `schema-push.sql`, `schema-disable-push.sql` e `schema-restore-push.sql` registram as migrações já aplicadas na ordem indicada (não reaplicar); `supabase/functions/one-push-worker/index.ts` é o código da função Edge, com validação de tickets temporários de uso único. As credenciais VAPID privadas permanecem no Vault. A função usa `SUPABASE_URL` e `SUPABASE_SERVICE_ROLE_KEY` fornecidos pelo ambiente. O agendamento no banco tenta novamente entregas temporariamente indisponíveis. A entrega em celulares reais depende de autorização e precisa ser testada no aparelho.

## Controle de acesso e recuperação de senha
Administradores autorizados podem bloquear/desbloquear contas comuns em Contas e permissões. Administradores são protegidos e não podem ser alterados por esse painel. A função Edge `one-account-access` verifica o token no Supabase Auth e resolve o destinatário no banco usando somente a função restrita ao service_role; aplica o bloqueio nativo via Auth Admin, sem devolver identificadores internos ou credenciais. O bloqueio preserva dados e impede login/refresh; as operações protegidas verificam o banimento no banco mesmo com JWT ainda válido. A interface verifica acesso antes de exibir a sessão, periodicamente e ao voltar ao aplicativo. A migração `schema-access.sql` já foi aplicada ao projeto.

Em Esqueci minha senha, informe o e-mail e abra o link de recuperação para definir uma senha de pelo menos 10 caracteres. O evento PASSWORD_RECOVERY direciona à redefinição; ao concluir, a ONE solicita o encerramento global das sessões de Auth. A recuperação não remove bloqueios administrativos. Para usuários externos à equipe do Supabase, configure um provedor SMTP próprio e confirme o Site URL e Redirect URLs. Não foi realizado envio de e-mail real neste teste.

## Blockchain ONE — registro encadeado experimental
A cadeia é uma auditoria centralizada das conclusões demonstrativas. Não há criptomoeda negociável, rede descentralizada, mineração, staking, transferências ou carteiras de chaves privadas. `schema-chain.sql` foi aplicada ao projeto; não reaplique. O bloco inicial é o gênese. Cada nova conclusão autorizada é vinculada atomicamente a um bloco; a trava da cabeça garante ordem serial, e os hashes SHA-256 incluem o hash anterior, o número de bloco, o horário de registro e um compromisso salgado do evento. O compromisso não copia dados pessoais ou respostas aos blocos; o nonce privado permanece no registro de conclusão. O histórico de atividades e o cálculo de pontos continuam inalterados. Registros antigos exclusivamente locais não integram a cadeia.

No perfil, Registro encadeado mostra os 30 últimos comprovantes do próprio usuário. A verificação administrativa testa a continuidade da cadeia, os hashes, os compromissos existentes e a cabeça. Alterações ordinárias de blocos são rejeitadas. Um proprietário privilegiado do banco ainda poderia alterar a estrutura e recalcular os registros; não é uma prova de imutabilidade independente. A exclusão de uma conta pode deixar um compromisso não vinculado, sem dados identificáveis diretos no bloco. Testes transacionais não persistem conclusões fictícias.


## ONE Network — cópia de auditoria 2226

- **2225 (Brasil)**: projeto principal responsável por autenticação, atividades e créditos internos sem valor monetário.
- **2226 (Estados Unidos)**: projeto separado `otwmcjandomhluaiqtni`, com cópia privada dos cabeçalhos do registro de auditoria. A cada minuto consulta a origem via HTTPS, valida a assinatura da resposta, a continuidade dos registros e os hashes antes de aceitar novos cabeçalhos. Nenhuma conta, senha, saldo, resposta ou identificador de usuário é replicado.
- Os scripts `schema-audit-copy-primary.sql` e `schema-audit-copy-replica.sql` documentam a instalação. A chave de sincronização fica no Vault, nunca no repositório. O painel administrativo de integridade consulta apenas o status do 2226.
- Esta cópia é assíncrona, somente de leitura e não substitui backup integral. Não há consenso distribuído, transferência de valores ou failover automático de autenticação/escrita; as novas atividades continuam dependentes de 2225. Ambos os projetos são gerenciados pelo Supabase e podem sofrer indisponibilidade.
