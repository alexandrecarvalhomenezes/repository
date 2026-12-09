# O Meu Mecânico

Histórico de manutenção do carro: a oficina lança o serviço, o dono confirma e avalia, e a nota fiscal conferida gera o selo Verificado.

- `prototipo/index.html`: protótipo navegável v2 (arquivo único, abre direto no navegador). Tem três perfis: proprietário, oficina e equipe. Os dados são de exemplo e ficam no navegador.
- `docs/especificacao.md`: regras de negócio, fontes de dados, custos e próximos passos.
- `supabase/schema.sql`: primeiro esquema do banco, com Row Level Security.
- `supabase/migrations/002_signup_and_guards.sql`: cria o perfil no cadastro e impede que alguém mude o próprio tipo de conta ou aprove a própria oficina.
- `app/`: o app de verdade (PWA em React + Vite + Supabase). Por enquanto tem entrar, criar conta (dono ou empresa), recuperar senha, meus dados e o cadastro da empresa.

## Rodar o app

```bash
cd app
cp .env.example .env
npm install
npm run dev
```

Para publicar na Vercel, use a pasta `app` como Root Directory. O comando de build é `npm run build` e a pasta de saída é `dist`.

