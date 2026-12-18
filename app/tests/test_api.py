def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200
    body = r.json()
    assert body["status"] == "ok"
    assert body["instance"]


def test_create_item(client):
    r = client.post("/items", json={"name": "Stylo", "description": "Bleu"})
    assert r.status_code == 201
    data = r.json()
    assert data["id"] == 1
    assert data["name"] == "Stylo"
    assert data["description"] == "Bleu"


def test_create_item_nom_vide_refuse(client):
    r = client.post("/items", json={"name": ""})
    assert r.status_code == 422


def test_list_items(client):
    client.post("/items", json={"name": "A"})
    client.post("/items", json={"name": "B"})
    r = client.get("/items")
    assert r.status_code == 200
    assert [i["name"] for i in r.json()] == ["A", "B"]


def test_get_item(client):
    client.post("/items", json={"name": "A"})
    r = client.get("/items/1")
    assert r.status_code == 200
    assert r.json()["name"] == "A"


def test_get_item_inexistant(client):
    r = client.get("/items/999")
    assert r.status_code == 404


def test_update_item(client):
    client.post("/items", json={"name": "A"})
    r = client.put("/items/1", json={"name": "A modifié", "description": "x"})
    assert r.status_code == 200
    assert r.json()["name"] == "A modifié"


def test_delete_item(client):
    client.post("/items", json={"name": "A"})
    assert client.delete("/items/1").status_code == 204
    assert client.get("/items/1").status_code == 404