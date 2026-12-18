# ONE — créditos internos
Interface responsiva de atividades demonstrativas e créditos internos sem valor monetário. Não há criptomoeda negociável, anúncios reais, compras, vendas ou transferências.

## Acesso e identificação
O cadastro e o acesso utilizam e-mail e senha por meio do Supabase Auth, com confirmação do e-mail. A senha não é armazenada pelo código da ONE. Não é solicitado CPF.

O banco atribui um identificador de usuário automaticamente:
- Agência: 001.
- Servidor do projeto ONE: 2225.
- Conta: sequência do banco, iniciando em 0001, com no mínimo quatro dígitos.
- Exemplo: 001 · 2225 · 0001.

A representação completa é única dentro do banco; o código de servidor precisa ser exclusivo entre os bancos. A sequência pode ter saltos e não reutiliza números de contas apagadas. Apenas o próprio usuário autenticado tem acesso de leitura ao seu identificador pela API. A habilitação de administradores é feita exclusivamente no banco; não existe concessão automática dessa função.

A implantação atual usa um único banco. O roteamento de autenticação entre diferentes bancos ainda não é implementado.

## Implantação
Abra index.html em um servidor web. A implantação principal fica em https://jkkjkjjkkj94-bit.github.io/one/.

No Supabase Auth, configure Site URL e Redirect URLs para https://jkkjkjjkkj94-bit.github.io/one/. Mantenha confirmação por e-mail habilitada e configure um provedor de envio adequado antes de abrir o cadastro ao público. A entrega real de e-mails não foi testada.

## Supabase e dados locais
O projeto ONE contém catálogo de teste somente para leitura (schema-demo.sql) e identificadores reais gerados pelo banco (schema-accounts.sql). As duas migrações já foram aplicadas ao projeto ONE: não reaplique ao mesmo banco.

O saldo, histórico e edição de atividades de demonstração permanecem no navegador e são separados por conta de acesso. Não há sincronização nem publicação de atividades personalizadas para outros usuários. Não use o protótipo para armazenar informações confidenciais, valores financeiros, ou registrar respostas reais de pesquisas.
