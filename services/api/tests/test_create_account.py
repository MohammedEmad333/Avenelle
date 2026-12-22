from avenelle.create_account import main

PASSWORD = "A synthetic owner phrase"


def answers(*values):
    queue = list(values)
    return lambda prompt: queue.pop(0)


def test_creates_one_account_that_can_sign_in(client, capsys):
    assert main(["Owner@Example.com"], ask=answers(PASSWORD, PASSWORD)) == 0
    output = capsys.readouterr()
    assert "owner@example.com" in output.out
    assert PASSWORD not in output.out + output.err
    response = client.post(
        "/v1/auth/login", json={"email": "owner@example.com", "password": PASSWORD}
    )
    assert response.status_code == 200

    # An existing account keeps its password.
    other = "Another synthetic phrase"
    assert main(["owner@example.com"], ask=answers(other, other)) == 1
    assert "Nothing changed" in capsys.readouterr().err
    assert (
        client.post(
            "/v1/auth/login", json={"email": "owner@example.com", "password": other}
        ).status_code
        == 401
    )


def test_rejects_mismatched_or_short_passwords(client, capsys):
    assert main(["a@example.com"], ask=answers(PASSWORD, PASSWORD + "x")) == 1
    assert main(["a@example.com"], ask=answers("short", "short")) == 1
    assert main(["not-an-email"], ask=answers(PASSWORD, PASSWORD)) == 1
    errors = capsys.readouterr().err
    assert PASSWORD not in errors
    assert (
        client.post(
            "/v1/auth/login", json={"email": "a@example.com", "password": PASSWORD}
        ).status_code
        == 401
    )
