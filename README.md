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
Em Perfil → Notificações, escolha Ativar neste aparelho e conceda a permissão. No iPhone/iPad 16.4 ou posterior, adicione o site à Tela de Início, abra o aplicativo instalado e ative as notificações. Em navegadores Android compatíveis, a instalação é opcional. A permissão é voluntária, com até cinco aparelhos por conta; sair da conta desativa a inscrição do aparelho. O aviso não contém texto da mensagem ou identificadores pessoais. A central autenticada é a fonte do conteúdo. O sistema operacional ou o navegador pode limitar a entrega.

`one-sw.js` não armazena páginas ou sessões. `schema-push.sql` registra as migrações já aplicadas (não reaplicar); `supabase/functions/one-push-worker/index.ts` é o código da função Edge, com validação de tickets temporários de uso único. As credenciais VAPID privadas permanecem no Vault. A função usa `SUPABASE_URL` e `SUPABASE_SERVICE_ROLE_KEY` fornecidos pelo ambiente. O agendamento no banco tenta novamente entregas temporariamente indisponíveis. A entrega em celulares reais depende de autorização e precisa ser testada no aparelho.
