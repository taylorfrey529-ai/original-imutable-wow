#include <arpa/inet.h>
#include <cerrno>
#include <csignal>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <limits>
#include <mutex>
#include <netinet/in.h>
#include <sstream>
#include <string>
#include <thread>
#include <sys/time.h>
#include <unordered_map>
#include <sys/socket.h>
#include <unistd.h>
#include <utility>
#include <vector>

namespace {

volatile std::sig_atomic_t g_running = 1;

void stop_server(int) {
    g_running = 0;
}

struct Config {
    std::string bind = "127.0.0.1";
    std::uint16_t port = 3724;
    std::string realm = "AgentsOfChatGPT";
    std::string world = "EasternKingdoms-Sandbox";
    std::size_t max_agents = 64;
};

struct Agent {
    std::string id;
    std::string name;
    double x = 0.0;
    double y = 0.0;
    double z = 0.0;
};

class Realm {
public:
    explicit Realm(Config config) : config_(std::move(config)) {}

    bool register_agent(const Agent& agent, std::string& error) {
        std::lock_guard<std::mutex> lock(mutex_);
        if (agents_.size() >= config_.max_agents) {
            error = "agent_limit";
            return false;
        }
        if (agent.id.empty() || agent.id.size() > 48 || agent.name.empty() || agent.name.size() > 80) {
            error = "invalid_identity";
            return false;
        }
        if (agents_.find(agent.id) != agents_.end()) {
            error = "duplicate_agent";
            return false;
        }
        agents_.emplace(agent.id, agent);
        return true;
    }

    bool move_agent(const std::string& id, double x, double y, double z, Agent& updated) {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it = agents_.find(id);
        if (it == agents_.end()) {
            return false;
        }
        it->second.x = clamp(x);
        it->second.y = clamp(y);
        it->second.z = clamp(z);
        updated = it->second;
        return true;
    }

    bool get_agent(const std::string& id, Agent& result) const {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it = agents_.find(id);
        if (it == agents_.end()) {
            return false;
        }
        result = it->second;
        return true;
    }

    std::vector<Agent> agents() const {
        std::lock_guard<std::mutex> lock(mutex_);
        std::vector<Agent> result;
        result.reserve(agents_.size());
        for (const auto& [unused, agent] : agents_) {
            (void)unused;
            result.push_back(agent);
        }
        return result;
    }

    void unregister_agent(const std::string& id) {
        std::lock_guard<std::mutex> lock(mutex_);
        agents_.erase(id);
    }

    const Config& config() const { return config_; }

private:
    static double clamp(double value) {
        constexpr double limit = 10000.0;
        if (value < -limit) return -limit;
        if (value > limit) return limit;
        return value;
    }

    Config config_;
    mutable std::mutex mutex_;
    std::unordered_map<std::string, Agent> agents_;
};

bool parse_unsigned(const std::string& value, unsigned long long& result) {
    if (value.empty()) return false;
    try {
        std::size_t consumed = 0;
        result = std::stoull(value, &consumed, 10);
        return consumed == value.size();
    } catch (...) {
        return false;
    }
}

bool parse_double(const std::string& value, double& result) {
    if (value.empty()) return false;
    try {
        std::size_t consumed = 0;
        result = std::stod(value, &consumed);
        return consumed == value.size() && std::isfinite(result);
    } catch (...) {
        return false;
    }
}

std::string trim(const std::string& value) {
    const auto first = value.find_first_not_of(" \t\r\n");
    if (first == std::string::npos) return {};
    const auto last = value.find_last_not_of(" \t\r\n");
    return value.substr(first, last - first + 1);
}

bool load_config(const std::string& path, Config& config, std::string& error) {
    std::ifstream input(path);
    if (!input) {
        error = "cannot_open_config";
        return false;
    }
    std::string line;
    std::size_t line_number = 0;
    while (std::getline(input, line)) {
        ++line_number;
        line = trim(line);
        if (line.empty() || line.front() == '#') continue;
        const auto equals = line.find('=');
        if (equals == std::string::npos) {
            error = "invalid_config_line_" + std::to_string(line_number);
            return false;
        }
        const std::string key = trim(line.substr(0, equals));
        const std::string value = trim(line.substr(equals + 1));
        if (key == "bind") {
            config.bind = value;
        } else if (key == "port") {
            unsigned long long port = 0;
            if (!parse_unsigned(value, port) || port > std::numeric_limits<std::uint16_t>::max()) {
                error = "invalid_port";
                return false;
            }
            config.port = static_cast<std::uint16_t>(port);
        } else if (key == "realm") {
            config.realm = value;
        } else if (key == "world") {
            config.world = value;
        } else if (key == "max_agents") {
            unsigned long long max_agents = 0;
            if (!parse_unsigned(value, max_agents) || max_agents == 0) {
                error = "invalid_max_agents";
                return false;
            }
            config.max_agents = static_cast<std::size_t>(max_agents);
        } else {
            error = "unknown_config_key_" + key;
            return false;
        }
    }
    return true;
}

bool send_line(int fd, const std::string& line) {
    const std::string payload = line + "\n";
    std::size_t sent = 0;
    while (sent < payload.size()) {
        const ssize_t count = send(fd, payload.data() + sent, payload.size() - sent, MSG_NOSIGNAL);
        if (count <= 0) return false;
        sent += static_cast<std::size_t>(count);
    }
    return true;
}

std::string agent_line(const Agent& agent) {
    std::ostringstream output;
    output << "AGENT id=" << agent.id << " name=" << agent.name
           << " pos=" << agent.x << ',' << agent.y << ',' << agent.z;
    return output.str();
}

void client_session(int fd, Realm& realm) {
    std::string agent_id;
    send_line(fd, "WELCOME realm=" + realm.config().realm + " world=" + realm.config().world + " protocol=agent-realm/1");
    send_line(fd, "READY commands=HELLO,PING,WHO,STATE,MOVE,SAY,QUIT");

    std::string buffer;
    char chunk[1024];
    bool connected = true;
    while (connected && g_running) {
        const ssize_t count = recv(fd, chunk, sizeof(chunk), 0);
        if (count <= 0) break;
        buffer.append(chunk, static_cast<std::size_t>(count));
        std::size_t newline = 0;
        while (connected && (newline = buffer.find('\n')) != std::string::npos) {
            std::string line = trim(buffer.substr(0, newline));
            buffer.erase(0, newline + 1);
            if (line.empty()) continue;
            std::istringstream input(line);
            std::string command;
            input >> command;
            if (command == "HELLO") {
                Agent candidate;
                input >> candidate.id >> candidate.name;
                std::string error;
                if (candidate.id.empty() || candidate.name.empty() || !realm.register_agent(candidate, error)) {
                    send_line(fd, "ERROR " + (error.empty() ? "invalid_hello" : error));
                } else {
                    agent_id = candidate.id;
                    send_line(fd, "JOINED " + agent_line(candidate));
                }
            } else if (command == "PING") {
                send_line(fd, "PONG");
            } else if (command == "WHO") {
                const auto all_agents = realm.agents();
                send_line(fd, "AGENTS count=" + std::to_string(all_agents.size()));
                for (const auto& agent : all_agents) send_line(fd, agent_line(agent));
            } else if (command == "STATE") {
                Agent current;
                if (agent_id.empty() || !realm.get_agent(agent_id, current)) {
                    send_line(fd, "ERROR not_joined");
                } else {
                    send_line(fd, "STATE " + agent_line(current));
                }
            } else if (command == "MOVE") {
                double x = 0.0, y = 0.0, z = 0.0;
                std::string x_text, y_text, z_text;
                input >> x_text >> y_text >> z_text;
                if (agent_id.empty() || !parse_double(x_text, x) || !parse_double(y_text, y) ||
                    !parse_double(z_text, z)) {
                    send_line(fd, "ERROR invalid_move");
                } else {
                    Agent updated;
                    if (!realm.move_agent(agent_id, x, y, z, updated)) {
                        send_line(fd, "ERROR not_joined");
                    } else {
                        send_line(fd, "MOVED " + agent_line(updated));
                    }
                }
            } else if (command == "SAY") {
                std::string message;
                std::getline(input, message);
                message = trim(message);
                if (agent_id.empty()) {
                    send_line(fd, "ERROR not_joined");
                } else if (message.empty() || message.size() > 240) {
                    send_line(fd, "ERROR invalid_message");
                } else {
                    send_line(fd, "CHAT from=" + agent_id + " text=" + message);
                }
            } else if (command == "QUIT") {
                send_line(fd, "BYE");
                connected = false;
            } else {
                send_line(fd, "ERROR unknown_command");
            }
        }
    }
    if (!agent_id.empty()) realm.unregister_agent(agent_id);
    shutdown(fd, SHUT_RDWR);
    close(fd);
}

int open_listener(const Config& config) {
    const int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    int reuse = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(config.port);
    if (inet_pton(AF_INET, config.bind.c_str(), &address.sin_addr) != 1) {
        close(fd);
        errno = EINVAL;
        return -1;
    }
    if (bind(fd, reinterpret_cast<sockaddr*>(&address), sizeof(address)) < 0 || listen(fd, 16) < 0) {
        close(fd);
        return -1;
    }
    // Keep shutdown deterministic even when no client is connecting. A signal
    // handler alone cannot reliably wake a blocking accept() on every libc.
    timeval accept_timeout{1, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &accept_timeout, sizeof(accept_timeout));
    return fd;
}

void print_usage(const char* executable) {
    std::cout << "Usage: " << executable << " [--config path] [--bind ipv4] [--port number]\n";
}

} // namespace

int main(int argc, char** argv) {
    Config config;
    std::string config_path;
    for (int index = 1; index < argc; ++index) {
        const std::string argument = argv[index];
        if (argument == "--help") {
            print_usage(argv[0]);
            return 0;
        }
        if (argument == "--config" && index + 1 < argc) {
            config_path = argv[++index];
        } else if (argument == "--bind" && index + 1 < argc) {
            config.bind = argv[++index];
        } else if (argument == "--port" && index + 1 < argc) {
            unsigned long long port = 0;
            if (!parse_unsigned(argv[++index], port) || port > std::numeric_limits<std::uint16_t>::max()) {
                std::cerr << "invalid --port\n";
                return 2;
            }
            config.port = static_cast<std::uint16_t>(port);
        } else {
            std::cerr << "unknown or incomplete option: " << argument << '\n';
            print_usage(argv[0]);
            return 2;
        }
    }
    if (!config_path.empty()) {
        std::string error;
        if (!load_config(config_path, config, error)) {
            std::cerr << "config error: " << error << '\n';
            return 2;
        }
    }

    std::signal(SIGINT, stop_server);
    std::signal(SIGTERM, stop_server);
    const int listener = open_listener(config);
    if (listener < 0) {
        std::cerr << "listen failed on " << config.bind << ':' << config.port << ": " << std::strerror(errno) << '\n';
        return 1;
    }
    Realm realm(config);
    std::cout << "AGENT_REALM_READY bind=" << config.bind << " port=" << config.port
              << " realm=" << config.realm << " world=" << config.world << std::endl;

    while (g_running) {
        sockaddr_in peer{};
        socklen_t peer_length = sizeof(peer);
        const int client = accept(listener, reinterpret_cast<sockaddr*>(&peer), &peer_length);
        if (client < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) continue;
            if (!g_running) break;
            std::cerr << "accept failed: " << std::strerror(errno) << '\n';
            continue;
        }
        std::thread(client_session, client, std::ref(realm)).detach();
    }
    shutdown(listener, SHUT_RDWR);
    close(listener);
    std::cout << "AGENT_REALM_STOPPED\n";
    return 0;
}
