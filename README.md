# ONE — protótipo demonstrativo
Interface responsiva de recompensas internas, sem valor monetário. A tela de acesso usa apenas uma conta fictícia. Não são solicitados CPFs, senhas reais ou respostas de usuários.

## Executar
Abra index.html no navegador. Para hospedar, sirva o arquivo como página estática.

## Supabase
O projeto separado one contém o catálogo e as configurações de teste. O aplicativo consulta esses dados usando somente uma chave publicável e permissões de leitura. Sem conexão, usa o catálogo local. O saldo, histórico, atividades personalizadas, edições de atividades e seus estados permanecem no navegador; não existe autenticação real, sincronização de contas ou emissão financeira. Nenhum anúncio real, transferência, compra ou venda é habilitado.

A definição do banco está em schema-demo.sql. A migração já foi aplicada ao projeto one; não reaplicar ao mesmo banco.
